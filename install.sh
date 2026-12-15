#!/usr/bin/env bash
# ==============================================================================
# Project:     NEXUS-PROXY (https://github.com/zavoruev-ai-pro/nexus)
# Author:      zavoruev-ai-pro
# Purpose:     Educational and research purposes only (Учебные и исследовательские цели)
# Terms:       Commercial use or redistribution without permission is prohibited.
#              Attribution to zavoruev-ai-pro/nexus is required for educational use.
# Disclaimer:  Provided "AS IS" without warranty. The user is solely responsible
#              for complying with applicable local laws.
# ==============================================================================
set -euo pipefail

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_DIR="/opt/nexus-proxy"
PANEL_PORT=2053
PANEL_PATH="/$(openssl rand -hex 6)"
PANEL_USER="nx_$(openssl rand -hex 4)"
PANEL_PASS="$(openssl rand -base64 12 | tr -dc 'a-zA-Z0-9')"
SUB_PORT=2098
INTERNAL_SUB_PORT=2098
SUB_TOKEN="$(openssl rand -hex 16)"
XRAY_BIN="/usr/local/x-ui/bin/xray-linux-amd64"
USER_DOMAIN=""
USE_HTTPS="false"
REALITY_DEST=""

log() { echo -e "${GREEN}[NEXUS] $1${NC}"; }
warn() { echo -e "${YELLOW}[!] $1${NC}"; }
err() { echo -e "${RED}[-] $1${NC}"; exit 1; }

check_env() {
    [[ $EUID -ne 0 ]] && err "Запустите установщик от имени root (sudo -i)"
    if ! grep -qiE "ubuntu|debian" /etc/os-release; then
        err "Поддерживаются только Ubuntu 22.04/24.04 и Debian 12."
    fi
    if [[ ! -f "$PROJECT_DIR/core/sub_server.py" || ! -f "$PROJECT_DIR/core/nexus-cli.sh" ]]; then
        err "Не найдены файлы проекта в папке $PROJECT_DIR/core/"
    fi
}

ask_domain() {
    echo "===================================================="
    echo "          НАСТРОЙКА ДОМЕНА И HTTPS ДЛЯ ПОДПИСКИ     "
    echo "===================================================="
    echo "Если у вас есть домен или поддомен, привязанный A-записью к IP этого сервера,"
    echo "введите его ниже для выпуска TLS-сертификата, маскировки и HTTPS-подписки."
    read -p "Введите домен (или нажмите Enter, чтобы пропустить): " USER_DOMAIN
    USER_DOMAIN=$(echo "$USER_DOMAIN" | tr -d '[:space:]')
}

prepare_system() {
    log "Обновление пакетов и установка зависимостей..."
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y -qq curl wget jq sqlite3 openssl ufw tar qrencode python3 nginx certbot python3-certbot-nginx fail2ban >/dev/null

    log "Активация TCP BBR..."
    if ! grep -q "net.core.default_qdisc=fq" /etc/sysctl.conf; then
        echo "net.core.default_qdisc=fq" >> /etc/sysctl.conf
        echo "net.ipv4.tcp_congestion_control=bbr" >> /etc/sysctl.conf
        sysctl -p >/dev/null 2>&1 || true
    fi

    log "Настройка файрвола UFW и Fail2ban..."
    ufw default deny incoming >/dev/null
    ufw default allow outgoing >/dev/null
    ufw allow 22/tcp >/dev/null
    ufw allow 80/tcp >/dev/null
    ufw allow 443/tcp >/dev/null
    ufw allow 8443/tcp >/dev/null
    ufw allow ${PANEL_PORT}/tcp >/dev/null
    ufw allow ${SUB_PORT}/tcp >/dev/null
    ufw --force enable >/dev/null

    cat > /etc/fail2ban/jail.local <<EOF
[sshd]
enabled = true
port = ssh
filter = sshd
logpath = /var/log/auth.log
maxretry = 3
bantime = 3600
findtime = 600
EOF
    systemctl enable --now fail2ban >/dev/null 2>&1 || true
    systemctl restart fail2ban >/dev/null 2>&1 || true
}

generate_decoy_site() {
    local web_root="/var/www/html"
    local site_domain="${USER_DOMAIN:-Edge Gateway}"
    mkdir -p "$web_root"

    local themes=(
        "Cloud Infrastructure & Edge Telemetry|Distributed node health monitoring and real-time latency analytics.|#0f172a|#38bdf8|System Operational"
        "AI Model Inference Sandbox|Private neural network endpoint for experimental NLP and vision tasks.|#18181b|#a855f7|Cluster Ready"
        "DevOps CI/CD Artifact Registry|Internal container mirror and automated build verification service.|#090d16|#10b981|Pipeline Active"
        "IoT Sensor Data Aggregator|Low-latency MQTT and HTTPS telemetry collector for smart grid devices.|#111827|#f59e0b|Gateway Online"
        "Personal Knowledge & Research Lab|Academic notes, network protocol benchmarks, and open-source drafts.|#1e1b4b|#6366f1|Node Synced"
    )

    local rand_idx=$((RANDOM % ${#themes[@]}))
    local selected="${themes[$rand_idx]}"
    local title desc bg_color accent_color status_text
    title=$(echo "$selected" | cut -d'|' -f1)
    desc=$(echo "$selected" | cut -d'|' -f2)
    bg_color=$(echo "$selected" | cut -d'|' -f3)
    accent_color=$(echo "$selected" | cut -d'|' -f4)
    status_text=$(echo "$selected" | cut -d'|' -f5)

    local node_id build_ver uptime_ms
    node_id=$(openssl rand -hex 4 | tr '[:lower:]' '[:upper:]')
    build_ver="v$((RANDOM % 4 + 1)).$((RANDOM % 9)).$((RANDOM % 20))"
    uptime_ms="$((RANDOM % 45 + 12))ms"

    cat << EOF > "${web_root}/index.html"
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>${title} — ${site_domain}</title>
    <style>
        body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; background: ${bg_color}; color: #f8fafc; display: flex; align-items: center; justify-content: center; min-height: 100vh; }
        .card { background: rgba(255,255,255,0.04); border: 1px solid rgba(255,255,255,0.1); border-radius: 16px; padding: 2.5rem; max-width: 520px; width: 90%; box-shadow: 0 20px 40px rgba(0,0,0,0.4); }
        .badge { display: inline-flex; align-items: center; gap: 8px; background: rgba(255,255,255,0.08); color: ${accent_color}; padding: 6px 14px; border-radius: 999px; font-size: 0.85rem; font-weight: 600; margin-bottom: 1.5rem; }
        .dot { width: 8px; height: 8px; border-radius: 50%; background: ${accent_color}; }
        h1 { font-size: 1.6rem; margin: 0 0 0.75rem 0; line-height: 1.3; }
        p { color: #94a3b8; line-height: 1.6; margin: 0 0 2rem 0; }
        .metrics { display: grid; grid-template-columns: repeat(3, 1fr); gap: 1rem; border-top: 1px solid rgba(255,255,255,0.1); padding-top: 1.5rem; font-size: 0.85rem; }
        .metric span { display: block; color: #64748b; margin-bottom: 4px; }
        .metric strong { color: #e2e8f0; font-family: monospace; font-size: 0.95rem; }
    </style>
</head>
<body>
    <div class="card">
        <div class="badge"><span class="dot"></span>${status_text}</div>
        <h1>${title}</h1>
        <p>${desc}</p>
        <div class="metrics">
            <div class="metric"><span>NODE ID</span><strong>EU-${node_id}</strong></div>
            <div class="metric"><span>LATENCY</span><strong>${uptime_ms}</strong></div>
            <div class="metric"><span>BUILD</span><strong>${build_ver}</strong></div>
        </div>
    </div>
</body>
</html>
EOF

    cat << 'EOF' > "${web_root}/robots.txt"
User-agent: *
Disallow: /
EOF
    log "Создан уникальный сайт-заглушка: ${title} (Node: EU-${node_id})"
}

setup_https_proxy() {
    generate_decoy_site

    if [[ -z "$USER_DOMAIN" ]]; then
        cat > "/etc/nginx/sites-available/nexus-sub" <<EOF
server {
    listen 80 default_server;
    server_name _;
    root /var/www/html;
    index index.html;

    location / {
        try_files \$uri \$uri/ =404;
    }
}
EOF
        ln -sf /etc/nginx/sites-available/nexus-sub /etc/nginx/sites-enabled/nexus-sub
        rm -f /etc/nginx/sites-enabled/default
        systemctl enable --now nginx >/dev/null 2>&1 || true
        systemctl restart nginx >/dev/null 2>&1 || true
        return
    fi

    log "Настройка Nginx и выпуск TLS-сертификата для ${USER_DOMAIN}..."
    HTTPS_SUB_PORT=2087
    ufw allow ${HTTPS_SUB_PORT}/tcp >/dev/null

    cat > "/etc/nginx/sites-available/nexus-sub" <<EOF
server {
    listen 80;
    server_name ${USER_DOMAIN};
    root /var/www/html;
    index index.html;

    location /.well-known/acme-challenge/ {
        root /var/www/html;
    }

    location / {
        try_files \$uri \$uri/ =404;
    }
}
EOF
    ln -sf /etc/nginx/sites-available/nexus-sub /etc/nginx/sites-enabled/nexus-sub
    rm -f /etc/nginx/sites-enabled/default
    systemctl enable --now nginx >/dev/null 2>&1 || true
    systemctl restart nginx

    local SSL_CERT_PATH=""
    local SSL_KEY_PATH=""

    if certbot certonly --webroot -w /var/www/html -d "$USER_DOMAIN" --non-interactive --agree-tos --register-unsafely-without-email >/dev/null 2>&1; then
        SSL_CERT_PATH="/etc/letsencrypt/live/${USER_DOMAIN}/fullchain.pem"
        SSL_KEY_PATH="/etc/letsencrypt/live/${USER_DOMAIN}/privkey.pem"

        mkdir -p /etc/letsencrypt/renewal-hooks/deploy
        cat > /etc/letsencrypt/renewal-hooks/deploy/reload-nginx.sh <<'HOOK'
#!/usr/bin/env bash
systemctl reload nginx
systemctl restart nexus-sub >/dev/null 2>&1 || true
HOOK
        chmod +x /etc/letsencrypt/renewal-hooks/deploy/reload-nginx.sh
        systemctl enable --now certbot.timer >/dev/null 2>&1 || true
        log "Доверенный TLS-сертификат Let's Encrypt выпущен, автопродление настроено!"
    else
        warn "Не удалось выпустить Let's Encrypt для ${USER_DOMAIN} (проверьте A-запись DNS)."
        warn "Генерация резервного самоподписанного сертификата на 10 лет..."
        mkdir -p /etc/nginx/ssl
        SSL_CERT_PATH="/etc/nginx/ssl/selfsigned.crt"
        SSL_KEY_PATH="/etc/nginx/ssl/selfsigned.key"
        openssl req -x509 -nodes -days 3650 -newkey rsa:2048 \
            -keyout "$SSL_KEY_PATH" \
            -out "$SSL_CERT_PATH" \
            -subj "/CN=${USER_DOMAIN}" >/dev/null 2>&1
    fi

    cat > "/etc/nginx/sites-available/nexus-sub" <<EOF
server {
    listen 80;
    server_name ${USER_DOMAIN};
    root /var/www/html;
    index index.html;

    location /.well-known/acme-challenge/ {
        root /var/www/html;
    }

    location / {
        try_files \$uri \$uri/ =404;
    }
}

server {
    listen 127.0.0.1:8444 ssl http2;
    server_name ${USER_DOMAIN};
    root /var/www/html;
    index index.html;

    ssl_certificate ${SSL_CERT_PATH};
    ssl_certificate_key ${SSL_KEY_PATH};
    ssl_protocols TLSv1.2 TLSv1.3;

    location / {
        try_files \$uri \$uri/ =404;
    }
}

server {
    listen ${HTTPS_SUB_PORT} ssl http2;
    server_name ${USER_DOMAIN};
    root /var/www/html;
    index index.html;

    ssl_certificate ${SSL_CERT_PATH};
    ssl_certificate_key ${SSL_KEY_PATH};
    ssl_protocols TLSv1.2 TLSv1.3;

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
EOF
    systemctl restart nginx
    ufw delete allow ${SUB_PORT}/tcp >/dev/null 2>&1 || true
    USE_HTTPS="true"
    SUB_PORT="$HTTPS_SUB_PORT"
}

install_panel() {
    local XUI_VERSION="v3.10.2"
    log "Установка стабильной версии панели управления 3X-UI (${XUI_VERSION})..."
    XUI_NONINTERACTIVE=1 XUI_SSL_MODE=none bash <(curl -Ls https://raw.githubusercontent.com/mhsanaei/3x-ui/master/install.sh) "$XUI_VERSION" >/dev/null 2>&1 || true
    systemctl stop x-ui
    /usr/local/x-ui/x-ui setting -username "$PANEL_USER" -password "$PANEL_PASS" -port "$PANEL_PORT" -webBasePath "$PANEL_PATH" >/dev/null
    systemctl start x-ui
    sleep 3
}

find_best_sni() {
    SERVER_IP=$(curl -s4 --max-time 5 ifconfig.me || curl -s4 --max-time 5 api.ipify.org)

    if [[ "$USE_HTTPS" == "true" ]]; then
        FOUND_SNI="$USER_DOMAIN"
        REALITY_DEST="127.0.0.1:8444"
        log "Используется ваш домен в качестве SNI: $FOUND_SNI (dest: $REALITY_DEST)"
        return
    fi

    log "Поиск крупных легитимных порталов в подсети провайдера (/22)..."
    FOUND_SNI=""

    CANDIDATES=$(python3 - << 'EOF'
import ssl, socket, ipaddress, urllib.request, re, subprocess
from concurrent.futures import ThreadPoolExecutor

try:
    my_ip = urllib.request.urlopen("https://api.ipify.org", timeout=5).read().decode().strip()
    net = ipaddress.ip_network(f"{my_ip}/22", strict=False)
except Exception:
    exit(0)

ctx = ssl.create_default_context()
ctx.check_hostname = False
ctx.verify_mode = ssl.CERT_NONE

def check(ip):
    ip_str = str(ip)
    if ip_str == my_ip:
        return None
    try:
        with socket.create_connection((ip_str, 443), timeout=1.2) as s:
            with ctx.wrap_socket(s, server_hostname=ip_str) as ss:
                if ss.version() != "TLSv1.3":
                    return None
                pem = ssl.DER_cert_to_PEM_cert(ss.getpeercert(binary_form=True))
                out = subprocess.check_output(
                    ["openssl", "x509", "-noout", "-ext", "subjectAltName"],
                    input=pem.encode(), stderr=subprocess.DEVNULL
                ).decode()
                doms = [d.replace("DNS:", "").strip() for d in re.findall(r"DNS:[^\s,]+", out) if "*" not in d]
                if not doms:
                    return None
                dom = doms[0]
                if re.match(r"^(mail|smtp|imap|pop|ns[0-9]*|dns|vps|vds|server|node|panel|cpanel|plesk|webmail|localhost)", dom, re.I):
                    return None
                req = urllib.request.Request(f"https://{dom}", headers={"User-Agent": "Mozilla/5.0"})
                with urllib.request.urlopen(req, timeout=2.0, context=ctx) as r:
                    html = r.read(150000).decode("utf-8", errors="ignore")
                    size = len(html)
                    links = len(re.findall(r"<a\s", html, re.I))
                    assets = len(re.findall(r"<(?:img|script|link)\b", html, re.I))
                    if size > 20480 and links >= 15 and assets >= 5:
                        bonus = 50000 if dom.count(".") == 1 else 0
                        return (size + bonus, dom, size)
    except Exception:
        pass
    return None

results = []
with ThreadPoolExecutor(max_workers=100) as ex:
    for r in ex.map(check, net.hosts()):
        if r:
            results.append(r)

results.sort(reverse=True)
for score, dom, size in results[:3]:
    print(f"{dom} {size}")
EOF
)

    if [[ -n "$CANDIDATES" ]]; then
        echo ""
        echo "=================================================================="
        echo "      НАЙДЕННЫЕ ЛЕГИТИМНЫЕ ПОРТАЛЫ В ПОДСЕТИ (TLS 1.3 + H2)       "
        echo "=================================================================="
        local idx=1
        local -a TOP_DOMAINS=()
        while IFS= read -r line; do
            [[ -z "$line" ]] && continue
            local dom size size_kb
            dom=$(echo "$line" | awk '{print $1}')
            size=$(echo "$line" | awk '{print $2}')
            size_kb=$((size / 1024))
            TOP_DOMAINS+=("$dom")
            printf "  %d) %-30s | Размер страницы: %4d КБ\n" "$idx" "$dom" "$size_kb"
            idx=$((idx + 1))
        done <<< "$CANDIDATES"
        echo "  0) microsoft.com                  | Проверенный глобальный SNI"
        echo "=================================================================="

        local choice=""
        read -rp "Выберите номер SNI [по умолчанию 1 - ${TOP_DOMAINS[0]}]: " choice
        choice="${choice// /}"

        if [[ "$choice" == "0" ]]; then
            FOUND_SNI="microsoft.com"
        elif [[ "$choice" =~ ^[1-3]$ ]] && (( choice <= ${#TOP_DOMAINS[@]} )); then
            FOUND_SNI="${TOP_DOMAINS[$((choice - 1))]}"
        else
            FOUND_SNI="${TOP_DOMAINS[0]}"
        fi
    else
        warn "Крупные порталы в локальной подсети не найдены (только VPS)."
        echo ""
        echo "=================================================================="
        echo "         ВЫБЕРИТЕ ПРОВЕРЕННЫЙ SNI ДЛЯ МАСКИРОВКИ REALITY          "
        echo "=================================================================="
        echo "  1) microsoft.com (по умолчанию)"
        echo "  2) apple.com"
        echo "  3) samsung.com"
        echo "  4) amd.com"
        echo "  5) googletagmanager.com"
        echo "=================================================================="

        local sni_choice=""
        read -rp "Ваш выбор [1-5, Enter = 1]: " sni_choice
        sni_choice="${sni_choice// /}"

        case "$sni_choice" in
            2) FOUND_SNI="apple.com" ;;
            3) FOUND_SNI="samsung.com" ;;
            4) FOUND_SNI="amd.com" ;;
            5) FOUND_SNI="googletagmanager.com" ;;
            *) FOUND_SNI="microsoft.com" ;;
        esac
    fi

    REALITY_DEST="${FOUND_SNI}:443"
    log "Выбран SNI для маскировки: $FOUND_SNI (dest: $REALITY_DEST)"
}

configure_protocols() {
    log "Генерация криптографических ключей и настройка протоколов..."
    KEYS=$($XRAY_BIN x25519)
    PRIV_KEY=$(echo "$KEYS" | awk -F': ' '/Private[[:space:]]*[Kk]ey:/ {print $2}' | tr -d '[:space:]')
    PUB_KEY=$(echo "$KEYS" | awk -F': ' '/(Public[[:space:]]*[Kk]ey|Password)/ {print $2}' | tr -d '[:space:]')

    if [[ -z "$PRIV_KEY" || -z "$PUB_KEY" ]]; then
        err "Не удалось сгенерировать ключи X25519. Вывод Xray: $KEYS"
    fi
    USER_UUID=$($XRAY_BIN uuid)
    SHORT_ID=$(openssl rand -hex 8)
    XHTTP_PATH="/$(openssl rand -hex 5)"

    mkdir -p "$INSTALL_DIR"
    cat > "$INSTALL_DIR/config.env" <<EOF
SERVER_IP="$SERVER_IP"
USER_DOMAIN="$USER_DOMAIN"
USE_HTTPS="$USE_HTTPS"
PANEL_PORT="$PANEL_PORT"
PANEL_PATH="$PANEL_PATH"
PANEL_USER="$PANEL_USER"
PANEL_PASS="$PANEL_PASS"
INTERNAL_SUB_PORT="$INTERNAL_SUB_PORT"
SUB_PORT="$SUB_PORT"
SUB_TOKEN="$SUB_TOKEN"
SNI="$FOUND_SNI"
PUB_KEY="$PUB_KEY"
USER_UUID="$USER_UUID"
SHORT_ID="$SHORT_ID"
XHTTP_PATH="$XHTTP_PATH"
EOF

    SNIFFING_JSON='{"enabled":true,"destOverride":["http","tls","quic","fakedns"]}'

    systemctl stop x-ui
    export PRIV_KEY PUB_KEY FOUND_SNI REALITY_DEST SHORT_ID USER_UUID XHTTP_PATH SNIFFING_JSON
    python3 - <<'PY'
import os, json, sqlite3, secrets

conn = sqlite3.connect("/etc/x-ui/x-ui.db")
cur = conn.cursor()

cur.execute("DELETE FROM client_traffics WHERE email IN ('main@nexus', 'xhttp@nexus')")
cur.execute("DELETE FROM inbounds WHERE port IN (443, 8443)")

def make_client(uuid, email, flow=""):
    return {
        "id": uuid,
        "flow": flow,
        "email": email,
        "limitIp": 0,
        "totalGB": 0,
        "expiryTime": 0,
        "enable": True,
        "tgId": "",
        "subId": secrets.token_hex(8),
        "reset": 0
    }

reality_settings = json.dumps({
    "clients": [make_client(os.environ["USER_UUID"], "main@nexus", "xtls-rprx-vision")],
    "decryption": "none",
    "fallbacks": []
})

reality_stream = json.dumps({
    "network": "tcp",
    "security": "reality",
    "realitySettings": {
        "show": False,
        "xver": 0,
        "dest": os.environ["REALITY_DEST"],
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
    "clients": [make_client(os.environ["USER_UUID"], "xhttp@nexus", "")],
    "decryption": "none",
    "fallbacks": []
})

xhttp_stream = json.dumps({
    "network": "xhttp",
    "security": "reality",
    "realitySettings": {
        "show": False,
        "xver": 0,
        "dest": os.environ["REALITY_DEST"],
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

cur.execute("""
    INSERT INTO inbounds (user_id, up, down, total, remark, enable, expiry_time, listen, port, protocol, settings, stream_settings, tag, sniffing)
    VALUES (1, 0, 0, 0, 'NEXUS-REALITY-443', 1, 0, '', 443, 'vless', ?, ?, 'inbound-443', ?)
""", (reality_settings, reality_stream, os.environ["SNIFFING_JSON"]))
id_443 = cur.lastrowid

cur.execute("""
    INSERT INTO inbounds (user_id, up, down, total, remark, enable, expiry_time, listen, port, protocol, settings, stream_settings, tag, sniffing)
    VALUES (1, 0, 0, 0, 'NEXUS-XHTTP-8443', 1, 0, '', 8443, 'vless', ?, ?, 'inbound-8443', ?)
""", (xhttp_settings, xhttp_stream, os.environ["SNIFFING_JSON"]))
id_8443 = cur.lastrowid

cur.execute("""
    INSERT INTO client_traffics (inbound_id, enable, email, up, down, expiry_time, total, reset)
    VALUES (?, 1, 'main@nexus', 0, 0, 0, 0, 0)
""", (id_443,))

cur.execute("""
    INSERT INTO client_traffics (inbound_id, enable, email, up, down, expiry_time, total, reset)
    VALUES (?, 1, 'xhttp@nexus', 0, 0, 0, 0, 0)
""", (id_8443,))

conn.commit()
conn.close()
PY
    unset PRIV_KEY PUB_KEY FOUND_SNI REALITY_DEST SHORT_ID USER_UUID XHTTP_PATH SNIFFING_JSON
    systemctl start x-ui
    sleep 3
}

deploy_files() {
    log "Установка модулей NEXUS-PROXY в систему..."
    cp "$PROJECT_DIR/core/sub_server.py" "$INSTALL_DIR/sub_server.py"
    chmod +x "$INSTALL_DIR/sub_server.py"

    cp "$PROJECT_DIR/core/nexus-cli.sh" /usr/local/bin/nexus
    chmod +x /usr/local/bin/nexus

    cp "$PROJECT_DIR/systemd/nexus-sub.service" /etc/systemd/system/nexus-sub.service
    systemctl daemon-reload
    systemctl enable --now nexus-sub.service >/dev/null 2>&1
}

check_env
ask_domain
prepare_system
setup_https_proxy
install_panel
find_best_sni
configure_protocols
deploy_files

log "Установка NEXUS-PROXY завершена!"
sleep 1
/usr/local/bin/nexus