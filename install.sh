#!/usr/bin/env bash
# ==============================================================================
# Project:     NEXUS-PROXY (https://github.com)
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
PANEL_USER="admin"
PANEL_PASS="$(openssl rand -base64 12 | tr -dc 'a-zA-Z0-9')"
SUB_PORT=2096
SUB_TOKEN="$(openssl rand -hex 16)"
XRAY_BIN="/usr/local/x-ui/bin/xray-linux-amd64"
COOKIE_FILE="/tmp/nexus_xui_cookie.txt"
USER_DOMAIN=""
USE_HTTPS="false"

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
    echo "Если у вас есть домен, привязанный A-записью к IP этого сервера,"
    echo "введите его ниже для выпуска TLS-сертификата и работы подписки по HTTPS."
    read -p "Введите домен (или нажмите Enter, чтобы пропустить): " USER_DOMAIN
    USER_DOMAIN=$(echo "$USER_DOMAIN" | tr -d '[:space:]')
}

prepare_system() {
    log "Обновление пакетов и установка зависимостей..."
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y -qq curl wget jq sqlite3 openssl ufw tar qrencode python3 nginx certbot python3-certbot-nginx >/dev/null

    log "Активация TCP BBR..."
    if ! grep -q "net.core.default_qdisc=fq" /etc/sysctl.conf; then
        echo "net.core.default_qdisc=fq" >> /etc/sysctl.conf
        echo "net.ipv4.tcp_congestion_control=bbr" >> /etc/sysctl.conf
        sysctl -p >/dev/null 2>&1 || true
    fi

    log "Настройка файрвола UFW..."
    ufw allow 22/tcp >/dev/null
    ufw allow 80/tcp >/dev/null
    ufw allow 443/tcp >/dev/null
    ufw allow 8443/tcp >/dev/null
    ufw allow ${SUB_PORT}/tcp >/dev/null
    ufw --force enable >/dev/null
}

setup_https_proxy() {
    if [[ -z "$USER_DOMAIN" ]]; then
        systemctl stop nginx >/dev/null 2>&1 || true
        systemctl disable nginx >/dev/null 2>&1 || true
        return
    fi

    log "Настройка Nginx и выпуск TLS-сертификата Let's Encrypt для ${USER_DOMAIN}..."
    HTTPS_SUB_PORT=2087
    ufw allow ${HTTPS_SUB_PORT}/tcp >/dev/null
    mkdir -p /var/www/html

    cat > "/etc/nginx/sites-available/nexus-sub" <<EOF
server {
    listen 80;
    server_name ${USER_DOMAIN};

    location /.well-known/acme-challenge/ {
        root /var/www/html;
    }

    location / {
        return 200 'OK';
        add_header Content-Type text/plain;
    }
}
EOF
    ln -sf /etc/nginx/sites-available/nexus-sub /etc/nginx/sites-enabled/nexus-sub
    rm -f /etc/nginx/sites-enabled/default
    systemctl restart nginx

    if certbot certonly --webroot -w /var/www/html -d "$USER_DOMAIN" --non-interactive --agree-tos --register-unsafely-without-email >/dev/null 2>&1; then
        cat > "/etc/nginx/sites-available/nexus-sub" <<EOF
server {
    listen 80;
    server_name ${USER_DOMAIN};

    location /.well-known/acme-challenge/ {
        root /var/www/html;
    }

    location / {
        return 444;
    }
}

server {
    listen ${HTTPS_SUB_PORT} ssl http2;
    server_name ${USER_DOMAIN};

    ssl_certificate /etc/letsencrypt/live/${USER_DOMAIN}/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/${USER_DOMAIN}/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;

    location /sub/ {
        proxy_pass http://127.0.0.1:${SUB_PORT}/sub/;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header User-Agent \$http_user_agent;
    }

    location / {
        return 404;
    }
}
EOF
        mkdir -p /etc/letsencrypt/renewal-hooks/deploy
        cat > /etc/letsencrypt/renewal-hooks/deploy/reload-nginx.sh <<'HOOK'
#!/usr/bin/env bash
systemctl reload nginx
HOOK
        chmod +x /etc/letsencrypt/renewal-hooks/deploy/reload-nginx.sh

        systemctl restart nginx
        ufw delete allow ${SUB_PORT}/tcp >/dev/null 2>&1 || true
        USE_HTTPS="true"
        SUB_PORT="$HTTPS_SUB_PORT"
        log "TLS-сертификат выпущен, автопродление настроено!"
    else
        warn "Не удалось выпустить сертификат для ${USER_DOMAIN}. Проверьте DNS-записи. Продолжаем по HTTP."
        systemctl stop nginx >/dev/null 2>&1 || true
    fi
}
install_panel() {
    log "Установка базового ядра и панели управления 3X-UI..."
    printf "n\n" | bash <(curl -Ls https://raw.githubusercontent.com/mhsanaei/3x-ui/master/install.sh) >/dev/null 2>&1 || true
    systemctl stop x-ui
    /usr/local/x-ui/x-ui setting -username "$PANEL_USER" -password "$PANEL_PASS" -port "$PANEL_PORT" -webBasePath "$PANEL_PATH" >/dev/null
    systemctl start x-ui
    sleep 3
}

find_best_sni() {
    SERVER_IP=$(curl -s4 ifconfig.me)
    if [[ "$USE_HTTPS" == "true" ]]; then
        FOUND_SNI="$USER_DOMAIN"
        log "Используется ваш домен в качестве SNI: $FOUND_SNI"
        return
    fi

    log "Сканирование подсети для подбора локального SNI (TLS 1.3)..."
    SUBNET=$(echo "$SERVER_IP" | cut -d'.' -f1-3)
    FOUND_SNI=""

    for i in $(shuf -i 1-254 -n 15); do
        TARGET_IP="${SUBNET}.${i}"
        [[ "$TARGET_IP" == "$SERVER_IP" ]] && continue
        DOMAIN=$(timeout 2 openssl s_client -connect "${TARGET_IP}:443" </dev/null 2>/dev/null | openssl x509 -noout -subject 2>/dev/null | sed -n 's/.*CN = //p' | tr -d '*')
        if [[ -n "$DOMAIN" && "$DOMAIN" == *.* && "$DOMAIN" != *"localhost"* ]]; then
            if timeout 2 openssl s_client -connect "${DOMAIN}:443" -tls1_3 -alpn h2 </dev/null 2>/dev/null | grep -q "TLSv1.3"; then
                FOUND_SNI="$DOMAIN"
                break
            fi
        fi
    done

    if [[ -z "$FOUND_SNI" ]]; then
        FOUND_SNI="www.microsoft.com"
        warn "Локальный сосед не найден. Выбран резервный SNI: $FOUND_SNI"
    else
        log "Выбран оптимальный SNI: $FOUND_SNI"
    fi
}

configure_protocols() {
    log "Генерация криптографических ключей и настройка протоколов..."
    KEYS=$($XRAY_BIN x25519)
    PRIV_KEY=$(echo "$KEYS" | awk '/Private key:/ {print $3}')
    PUB_KEY=$(echo "$KEYS" | awk '/Public key:/ {print $3}')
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
INTERNAL_SUB_PORT="2096"
SUB_PORT="$SUB_PORT"
SUB_TOKEN="$SUB_TOKEN"
SNI="$FOUND_SNI"
PUB_KEY="$PUB_KEY"
USER_UUID="$USER_UUID"
SHORT_ID="$SHORT_ID"
XHTTP_PATH="$XHTTP_PATH"
EOF

    API_URL="http://127.0.0.1:${PANEL_PORT}${PANEL_PATH}"
    curl -s -c "$COOKIE_FILE" -X POST "${API_URL}/login" -d "username=${PANEL_USER}&password=${PANEL_PASS}" >/dev/null

    REALITY_JSON=$(jq -n \
        --arg uuid "$USER_UUID" --arg priv "$PRIV_KEY" --arg pub "$PUB_KEY" \
        --arg sni "$FOUND_SNI" --arg sid "$SHORT_ID" \
        '{
            up: 0, down: 0, total: 0, remark: "NEXUS-REALITY-443", enable: true, expiryTime: 0,
            listen: "", port: 443, protocol: "vless",
            settings: ({clients: [{id: $uuid, flow: "xtls-rprx-vision", email: "main@nexus", limitIp: 0, totalGB: 0, expiryTime: 0, enable: true}], decryption: "none", fallbacks: []} | tostring),
            streamSettings: ({
                network: "tcp", security: "reality",
                realitySettings: {
                    show: false, xver: 0, dest: ($sni + ":443"), serverNames: [$sni],
                    privateKey: $priv, minClient: "", maxClient: "", maxTimediff: 0, shortIds: [$sid],
                    settings: {publicKey: $pub, fingerprint: "chrome", serverName: "", spiderX: "/"}
                },
                tcpSettings: {acceptProxyProtocol: false, header: {type: "none"}}
            } | tostring),
            sniffing: ({enabled: true, destOverride: ["http", "tls", "quic", "fakedns"]} | tostring)
        }')

    curl -s -b "$COOKIE_FILE" -X POST "${API_URL}/panel/api/inbounds/add" -H "Content-Type: application/json" -d "$REALITY_JSON" >/dev/null

    XHTTP_JSON=$(jq -n \
        --arg uuid "$USER_UUID" --arg priv "$PRIV_KEY" --arg pub "$PUB_KEY" \
        --arg sni "$FOUND_SNI" --arg sid "$SHORT_ID" --arg path "$XHTTP_PATH" \
        '{
            up: 0, down: 0, total: 0, remark: "NEXUS-XHTTP-8443", enable: true, expiryTime: 0,
            listen: "", port: 8443, protocol: "vless",
            settings: ({clients: [{id: $uuid, flow: "", email: "xhttp@nexus", limitIp: 0, totalGB: 0, expiryTime: 0, enable: true}], decryption: "none", fallbacks: []} | tostring),
            streamSettings: ({
                network: "xhttp", security: "reality",
                realitySettings: {
                    show: false, xver: 0, dest: ($sni + ":443"), serverNames: [$sni],
                    privateKey: $priv, minClient: "", maxClient: "", maxTimediff: 0, shortIds: [$sid],
                    settings: {publicKey: $pub, fingerprint: "chrome", serverName: "", spiderX: "/"}
                },
                xhttpSettings: {path: $path, host: "", mode: "auto"}
            } | tostring),
            sniffing: ({enabled: true, destOverride: ["http", "tls", "quic", "fakedns"]} | tostring)
        }')

    curl -s -b "$COOKIE_FILE" -X POST "${API_URL}/panel/api/inbounds/add" -H "Content-Type: application/json" -d "$XHTTP_JSON" >/dev/null
    rm -f "$COOKIE_FILE"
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

