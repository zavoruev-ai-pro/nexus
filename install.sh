#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# NEXUS-PROXY v2.0.0 — Automated Installation Script (3X-UI v3.10.2+ Ready)
# ==============================================================================

INSTALL_DIR="/opt/nexus-proxy"
ENV_FILE="${INSTALL_DIR}/config.env"
XUI_VERSION="v3.10.2"
INTERNAL_SUB_PORT="2098"
SUB_PORT="2087"
PANEL_PORT="2053"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

log_info()  { echo -e "${CYAN}[INFO]${NC} $1"; }
log_ok()    { echo -e "${GREEN}[OK]${NC} $1"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_err()   { echo -e "${RED}[ERROR]${NC} $1"; exit 1; }

if [[ $EUID -ne 0 ]]; then
    log_err "Запустите скрипт от имени root (sudo bash install.sh)"
fi

prepare_system() {
    log_info "Обновление пакетов и установка зависимостей..."
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y -qq curl wget jq sqlite3 openssl uuid-runtime python3 \
        nginx certbot python3-certbot-nginx ufw fail2ban qrencode net-tools dnsutils

    log_info "Настройка базового файрвола UFW и Fail2ban..."
    ufw default deny incoming >/dev/null
    ufw default allow outgoing >/dev/null
    ufw allow 22/tcp >/dev/null
    ufw allow 80/tcp >/dev/null
    ufw allow 443/tcp >/dev/null
    ufw allow 8443/tcp >/dev/null
    ufw allow ${PANEL_PORT}/tcp >/dev/null
    ufw allow ${SUB_PORT}/tcp >/dev/null
    echo "y" | ufw enable >/dev/null

    cat << 'EOF' > /etc/fail2ban/jail.local
[sshd]
enabled = true
port = ssh
filter = sshd
logpath = /var/log/auth.log
maxretry = 5
bantime = 3600
EOF
    systemctl enable fail2ban >/dev/null 2>&1
    systemctl restart fail2ban >/dev/null 2>&1
    log_ok "Система, UFW и Fail2ban настроены."
}

detect_network() {
    SERVER_IP=$(curl -s4 --max-time 5 https://api.ipify.org || curl -s4 --max-time 5 https://ifconfig.me)
    if [[ -z "$SERVER_IP" ]]; then
        log_err "Не удалось определить внешний IPv4-адрес сервера."
    fi
    log_ok "Внешний IP сервера: ${SERVER_IP}"
}

ask_domain_and_sni() {
    echo ""
    echo -e "${CYAN}=== Настройка домена и маскировки REALITY ===${NC}"
    read -rp "Введите ваш домен/поддомен (с настроенной A-записью) или нажмите Enter для работы по IP: " USER_DOMAIN
    USER_DOMAIN=$(echo "$USER_DOMAIN" | xargs)

    USE_HTTPS="false"
    mkdir -p /var/www/nexus-decoy
    cat << 'EOF' > /var/www/nexus-decoy/index.html
<!DOCTYPE html>
<html lang="en">
<head><meta charset="UTF-8"><title>System Status</title></head>
<body style="font-family:sans-serif;text-align:center;padding-top:15%;">
<h2>Node Operational</h2><p>All services are running normally.</p>
</body>
</html>
EOF

    if [[ -n "$USER_DOMAIN" ]]; then
        log_info "Подготовка Nginx для проверки домена и выпуска SSL-сертификата Let's Encrypt для ${USER_DOMAIN}..."
        cat << EOF > /etc/nginx/sites-available/nexus-proxy
server {
    listen 80;
    server_name ${USER_DOMAIN};
    root /var/www/nexus-decoy;
    index index.html;

    location /.well-known/acme-challenge/ {
        root /var/www/nexus-decoy;
    }

    location / {
        try_files \$uri \$uri/ =404;
    }
}
EOF
        rm -f /etc/nginx/sites-enabled/default
        ln -sf /etc/nginx/sites-available/nexus-proxy /etc/nginx/sites-enabled/nexus-proxy
        nginx -t >/dev/null
        systemctl enable nginx >/dev/null 2>&1
        systemctl restart nginx

        if certbot certonly --webroot -w /var/www/nexus-decoy --non-interactive --agree-tos --register-unsafely-without-email -d "$USER_DOMAIN"; then
            USE_HTTPS="true"
            FOUND_SNI="$USER_DOMAIN"
            REALITY_DEST="127.0.0.1:8444"

            mkdir -p /etc/letsencrypt/renewal-hooks/deploy
            cat << 'HOOK' > /etc/letsencrypt/renewal-hooks/deploy/reload-nexus.sh
#!/usr/bin/env bash
systemctl reload nginx
systemctl restart nexus-sub >/dev/null 2>&1 || true
HOOK
            chmod +x /etc/letsencrypt/renewal-hooks/deploy/reload-nexus.sh
            systemctl enable --now certbot.timer >/dev/null 2>&1 || true
            log_ok "Сертификат Let's Encrypt для ${USER_DOMAIN} выпущен, автопродление через webroot настроено!"
        else
            log_warn "Не удалось выпустить сертификат Let's Encrypt. Переключаемся на режим работы по IP."
            USER_DOMAIN=""
        fi
    fi

    if [[ "$USE_HTTPS" == "false" ]]; then
        echo ""
        echo "Выберите SNI для маскировки REALITY:"
        echo "  0) www.microsoft.com (рекомендуется по умолчанию)"
        echo "  1) www.samsung.com"
        echo "  2) aws.amazon.com"
        echo "  3) Ввести свой домен вручную"
        read -rp "Ваш выбор [0-3] (по умолчанию 0): " SNI_CHOICE
        case "${SNI_CHOICE:-0}" in
            1) FOUND_SNI="www.samsung.com" ;;
            2) FOUND_SNI="aws.amazon.com" ;;
            3) read -rp "Введите SNI домен: " FOUND_SNI ;;
            *) FOUND_SNI="www.microsoft.com" ;;
        esac
        REALITY_DEST="${FOUND_SNI}:443"
        log_ok "Выбран SNI: ${FOUND_SNI} (цель: ${REALITY_DEST})"
    fi
}

setup_nginx_decoy() {
    log_info "Настройка веб-заглушки Nginx и обратного прокси подписки..."

    if [[ "$USE_HTTPS" == "true" ]]; then
        SSL_CERT="/etc/letsencrypt/live/${USER_DOMAIN}/fullchain.pem"
        SSL_KEY="/etc/letsencrypt/live/${USER_DOMAIN}/privkey.pem"
        SERVER_NAME="$USER_DOMAIN"
    else
        mkdir -p /etc/nginx/ssl
        SSL_CERT="/etc/nginx/ssl/selfsigned.crt"
        SSL_KEY="/etc/nginx/ssl/selfsigned.key"
        openssl req -x509 -nodes -days 3650 -newkey rsa:2048 \
            -keyout "$SSL_KEY" -out "$SSL_CERT" -subj "/CN=${SERVER_IP}" >/dev/null 2>&1
        SERVER_NAME="_"
    fi

    cat << EOF > /etc/nginx/sites-available/nexus-proxy
server {
    listen 80;
    server_name ${SERVER_NAME};
    root /var/www/nexus-decoy;
    index index.html;

    location /.well-known/acme-challenge/ {
        root /var/www/nexus-decoy;
    }

    location /sub/ {
        proxy_pass http://127.0.0.1:${INTERNAL_SUB_PORT}/sub/;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header User-Agent \$http_user_agent;
    }

    location / {
        try_files \$uri \$uri/ =404;
    }
}

server {
    listen 127.0.0.1:8444 ssl http2;
    server_name ${SERVER_NAME};
    ssl_certificate ${SSL_CERT};
    ssl_certificate_key ${SSL_KEY};
    ssl_protocols TLSv1.2 TLSv1.3;
    root /var/www/nexus-decoy;
    index index.html;

    location / {
        try_files \$uri \$uri/ =404;
    }
}

server {
    listen ${SUB_PORT} ssl http2;
    server_name ${SERVER_NAME};
    ssl_certificate ${SSL_CERT};
    ssl_certificate_key ${SSL_KEY};
    ssl_protocols TLSv1.2 TLSv1.3;

    location /sub/ {
        proxy_pass http://127.0.0.1:${INTERNAL_SUB_PORT}/sub/;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header User-Agent \$http_user_agent;
    }

    location / {
        root /var/www/nexus-decoy;
        index index.html;
    }
}
EOF

    rm -f /etc/nginx/sites-enabled/default
    ln -sf /etc/nginx/sites-available/nexus-proxy /etc/nginx/sites-enabled/nexus-proxy
    nginx -t >/dev/null
    systemctl enable nginx >/dev/null 2>&1
    systemctl restart nginx
    log_ok "Nginx настроен и запущен."
}

install_3xui() {
    log_info "Установка панели 3X-UI (${XUI_VERSION})..."
    if [[ ! -f /usr/local/x-ui/x-ui ]]; then
        bash <(curl -Ls "https://raw.githubusercontent.com/MHSanaei/3x-ui/${XUI_VERSION}/install.sh") << 'EOF'
n
EOF
    fi

    PANEL_PATH="/$(openssl rand -hex 6)"
    PANEL_USER="nx_$(openssl rand -hex 4)"
    PANEL_PASS="$(openssl rand -base64 16 | tr -dc 'a-zA-Z0-9' | head -c 16)"

    /usr/local/x-ui/x-ui setting -username "$PANEL_USER" -password "$PANEL_PASS" -port "$PANEL_PORT" -webBasePath "$PANEL_PATH" >/dev/null
    log_ok "Панель 3X-UI настроена (случайный логин: ${PANEL_USER})."
}

configure_protocols() {
    log_info "Генерация ключей REALITY и настройка подключений VLESS (443 и 8443)..."
    XRAY_BIN=$(find /usr/local/x-ui/bin -maxdepth 1 -name "xray-linux-*" | head -n 1)
    KEYS_OUT=$("$XRAY_BIN" x25519)
    PRIV_KEY=$(echo "$KEYS_OUT" | grep -iE "Private|PrivateKey" | awk -F': ' '{print $2}' | xargs)
    PUB_KEY=$(echo "$KEYS_OUT" | grep -iE "Public|Password" | awk -F': ' '{print $2}' | xargs)

    SHORT_ID=$(openssl rand -hex 8)
    USER_UUID=$(uuidgen)
    XHTTP_PATH="/$(openssl rand -hex 5)"
    SUB_TOKEN=$(openssl rand -hex 16)

    systemctl stop x-ui
    sleep 1

    export PRIV_KEY PUB_KEY FOUND_SNI REALITY_DEST SHORT_ID USER_UUID XHTTP_PATH
    python3 - << 'PY'
import os, json, sqlite3, secrets, time

conn = sqlite3.connect("/etc/x-ui/x-ui.db")
cur = conn.cursor()

# Очистка предыдущих записей NEXUS во всех таблицах 3X-UI v3.10.2
cur.execute("DELETE FROM client_inbounds WHERE inbound_id IN (SELECT id FROM inbounds WHERE port IN (443, 8443))")
cur.execute("DELETE FROM client_inbounds WHERE client_id IN (SELECT id FROM clients WHERE email IN ('main@nexus', 'xhttp@nexus'))")
cur.execute("DELETE FROM clients WHERE email IN ('main@nexus', 'xhttp@nexus')")
cur.execute("DELETE FROM client_traffics WHERE email IN ('main@nexus', 'xhttp@nexus')")
cur.execute("DELETE FROM inbounds WHERE port IN (443, 8443)")

sub_id_main = secrets.token_hex(8)
sub_id_xhttp = secrets.token_hex(8)
now_ms = int(time.time() * 1000)

def make_client(uuid, email, sub_id, flow=""):
    return {
        "id": uuid,
        "flow": flow,
        "email": email,
        "limitIp": 0,
        "totalGB": 0,
        "expiryTime": 0,
        "enable": True,
        "tgId": 0,
        "subId": sub_id,
        "reset": 0
    }

sniffing_json = json.dumps({
    "enabled": True,
    "destOverride": ["http", "tls", "quic", "fakedns"]
})

reality_settings = json.dumps({
    "clients": [make_client(os.environ["USER_UUID"], "main@nexus", sub_id_main, "xtls-rprx-vision")],
    "decryption": "none",
    "fallbacks": []
})

reality_stream = json.dumps({
    "network": "tcp",
    "security": "reality",
    "realitySettings": {
        "show": False,
        "xver": 0,
        "target": os.environ["REALITY_DEST"],
        "serverNames": [os.environ["FOUND_SNI"]],
        "privateKey": os.environ["PRIV_KEY"],
        "minClient": "",
        "maxClient": "",
        "maxTimediff": 0,
        "shortIds": [os.environ["SHORT_ID"]],
        "settings": {
            "publicKey": os.environ["PUB_KEY"],
            "fingerprint": "chrome",
            "serverName": "",
            "spiderX": "/"
        }
    },
    "tcpSettings": {"acceptProxyProtocol": False, "header": {"type": "none"}}
})

xhttp_settings = json.dumps({
    "clients": [make_client(os.environ["USER_UUID"], "xhttp@nexus", sub_id_xhttp, "")],
    "decryption": "none",
    "fallbacks": []
})

xhttp_stream = json.dumps({
    "network": "xhttp",
    "security": "reality",
    "realitySettings": {
        "show": False,
        "xver": 0,
        "target": os.environ["REALITY_DEST"],
        "serverNames": [os.environ["FOUND_SNI"]],
        "privateKey": os.environ["PRIV_KEY"],
        "minClient": "",
        "maxClient": "",
        "maxTimediff": 0,
        "shortIds": [os.environ["SHORT_ID"]],
        "settings": {
            "publicKey": os.environ["PUB_KEY"],
            "fingerprint": "chrome",
            "serverName": "",
            "spiderX": "/"
        }
    },
    "xhttpSettings": {"path": os.environ["XHTTP_PATH"], "host": "", "mode": "auto"}
})

sql_inb = (
    "INSERT INTO inbounds (user_id, up, down, total, remark, enable, expiry_time, "
    "listen, port, protocol, settings, stream_settings, tag, sniffing) "
    "VALUES (1, 0, 0, 0, ?, 1, 0, '', ?, 'vless', ?, ?, ?, ?)"
)
cur.execute(sql_inb, ('NEXUS-REALITY-443', 443, reality_settings, reality_stream, 'inbound-443', sniffing_json))
id_443 = cur.lastrowid

cur.execute(sql_inb, ('NEXUS-XHTTP-8443', 8443, xhttp_settings, xhttp_stream, 'inbound-8443', sniffing_json))
id_8443 = cur.lastrowid

sql_tr = (
    "INSERT INTO client_traffics (inbound_id, enable, email, up, down, expiry_time, total, reset) "
    "VALUES (?, 1, ?, 0, 0, 0, 0, 0)"
)
cur.execute(sql_tr, (id_443, 'main@nexus'))
cur.execute(sql_tr, (id_8443, 'xhttp@nexus'))

# Регистрация клиентов в глобальной таблице clients и привязка через client_inbounds (3X-UI v3.10.2+)
sql_client = (
    "INSERT INTO clients (email, sub_id, uuid, flow, total_gb, expiry_time, enable, tg_id, comment, created_at, updated_at) "
    "VALUES (?, ?, ?, ?, 0, 0, 1, 0, ?, ?, ?)"
)
cur.execute(sql_client, ('main@nexus', sub_id_main, os.environ["USER_UUID"], 'xtls-rprx-vision', 'NEXUS REALITY 443', now_ms, now_ms))
client_id_443 = cur.lastrowid

cur.execute(sql_client, ('xhttp@nexus', sub_id_xhttp, os.environ["USER_UUID"], '', 'NEXUS XHTTP 8443', now_ms, now_ms))
client_id_8443 = cur.lastrowid

sql_link = "INSERT INTO client_inbounds (client_id, inbound_id, flow_override, created_at) VALUES (?, ?, ?, ?)"
cur.execute(sql_link, (client_id_443, id_443, 'xtls-rprx-vision', now_ms))
cur.execute(sql_link, (client_id_8443, id_8443, '', now_ms))

conn.commit()
conn.close()
PY

    systemctl start x-ui
    sleep 3

    python3 - << 'PY'
import os, json

cfg_path = "/usr/local/x-ui/bin/config.json"
if os.path.exists(cfg_path):
    with open(cfg_path, "r") as f:
        cfg = json.load(f)
    for inb in cfg.get("inbounds", []):
        if inb.get("port") == 443:
            inb["settings"]["clients"] = [{
                "id": os.environ["USER_UUID"],
                "flow": "xtls-rprx-vision",
                "email": "main@nexus"
            }]
        elif inb.get("port") == 8443:
            inb["settings"]["clients"] = [{
                "id": os.environ["USER_UUID"],
                "flow": "",
                "email": "xhttp@nexus"
            }]
    with open(cfg_path, "w") as f:
        json.dump(cfg, f, indent=2)
PY

    systemctl restart x-ui
    sleep 2
    log_ok "Подключения VLESS REALITY (443) и XHTTP (8443) активны и зарегистрированы в разделе «Клиенты»."
}

deploy_files() {
    log_info "Развёртывание службы единой подписки и CLI-меню..."
    mkdir -p "${INSTALL_DIR}/core"

    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    if [[ -f "${SCRIPT_DIR}/core/sub_server.py" ]]; then
        cp "${SCRIPT_DIR}/core/sub_server.py" "${INSTALL_DIR}/core/sub_server.py"
        chmod +x "${INSTALL_DIR}/core/sub_server.py"
    fi

    if [[ -f "${SCRIPT_DIR}/core/nexus-cli.sh" ]]; then
        cp "${SCRIPT_DIR}/core/nexus-cli.sh" /usr/local/bin/nexus
        chmod +x /usr/local/bin/nexus
    elif [[ -f "${SCRIPT_DIR}/nexus-cli.sh" ]]; then
        cp "${SCRIPT_DIR}/nexus-cli.sh" /usr/local/bin/nexus
        chmod +x /usr/local/bin/nexus
    fi

    cat << EOF > "$ENV_FILE"
SERVER_IP="${SERVER_IP}"
USER_DOMAIN="${USER_DOMAIN}"
USE_HTTPS="${USE_HTTPS}"
INTERNAL_SUB_PORT="${INTERNAL_SUB_PORT}"
SUB_PORT="${SUB_PORT}"
SNI="${FOUND_SNI}"
PUB_KEY="${PUB_KEY}"
SHORT_ID="${SHORT_ID}"
USER_UUID="${USER_UUID}"
XHTTP_PATH="${XHTTP_PATH}"
SUB_TOKEN="${SUB_TOKEN}"
PANEL_PORT="${PANEL_PORT}"
PANEL_PATH="${PANEL_PATH}"
PANEL_USER="${PANEL_USER}"
PANEL_PASS="${PANEL_PASS}"
EOF
    chmod 600 "$ENV_FILE"

    unset PRIV_KEY PUB_KEY FOUND_SNI REALITY_DEST SHORT_ID USER_UUID XHTTP_PATH

    cat << EOF > /etc/systemd/system/nexus-sub.service
[Unit]
Description=NEXUS-PROXY Unified Subscription Server
After=network.target x-ui.service

[Service]
Type=simple
User=root
WorkingDirectory=${INSTALL_DIR}
ExecStart=/usr/bin/python3 ${INSTALL_DIR}/core/sub_server.py
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    systemctl enable nexus-sub >/dev/null 2>&1
    systemctl restart nexus-sub
    log_ok "Служба подписки nexus-sub запущена."
}

main() {
    prepare_system
    detect_network
    ask_domain_and_sni
    setup_nginx_decoy
    install_3xui
    configure_protocols
    deploy_files

    echo ""
    echo -e "${GREEN}================================================================${NC}"
    echo -e "${GREEN}   NEXUS-PROXY успешно установлен и готов к работе!             ${NC}"
    echo -e "${GREEN}================================================================${NC}"
    echo -e "Управление и QR-коды: выполните команду ${CYAN}sudo nexus${NC}"
    echo -e "Логин панели 3X-UI:   ${YELLOW}${PANEL_USER}${NC}"
    echo -e "Пароль панели 3X-UI:  ${YELLOW}${PANEL_PASS}${NC}"
    echo -e "Путь панели 3X-UI:    ${YELLOW}${PANEL_PATH}${NC}"
    echo -e "${GREEN}================================================================${NC}"
}

main "$@"