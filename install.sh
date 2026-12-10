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
    listen ${HTTPS_SUB_PORT} ssl http2;
    server_name ${USER_DOMAIN};
    root /var/www/html;
    index index.html;

    ssl_certificate ${SSL_CERT_PATH};
    ssl_certificate_key ${SSL_KEY_PATH};
    ssl_protocols TLSv1.2 TLSv1.3;

    location /sub/ {
        proxy_pass http://127.0.0.1:${SUB_PORT}/sub/;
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
        log "Используется ваш домен в качестве SNI: $FOUND_SNI"
        return
    fi

    log "Параллельное сканирование всей подсети /24 и оценка кандидатов SNI..."
    SUBNET=$(echo "$SERVER_IP" | cut -d'.' -f1-3)
    FOUND_SNI=""

    CANDIDATES=$(seq 1 254 | xargs -P 50 -I {} bash -c '
        TARGET_IP="'"$SUBNET"'.{}"
        [[ "$TARGET_IP" == "'"$SERVER_IP"'" ]] && exit 0

        CERT_INFO=$(timeout 2 openssl s_client -connect "${TARGET_IP}:443" -tls1_3 -alpn h2 </dev/null 2>/dev/null || true)
        echo "$CERT_INFO" | grep -q "TLSv1.3" || exit 0

        DOMAIN=$(echo "$CERT_INFO" | openssl x509 -noout -subject 2>/dev/null | sed -n "s/.*CN = //p" | tr -d "* " || true)
        [[ -z "$DOMAIN" || "$DOMAIN" != *.* ]] && exit 0

        if [[ "$DOMAIN" =~ ^(mail|smtp|imap|pop|ns[0-9]*|dns|vps|vds|server|node|panel|cpanel|plesk|webmail|localhost|.*\.local|.*\.internal) ]]; then
            exit 0
        fi

        RESOLVED_IP=$(getent ahostsv4 "$DOMAIN" 2>/dev/null | awk "{print \$1; exit}" || true)
        [[ "$RESOLVED_IP" != "$TARGET_IP" ]] && exit 0

        METRICS=$(curl -sL -o /dev/null -w "%{http_code} %{size_download} %{time_total}" --max-time 3 "https://${DOMAIN}/" 2>/dev/null || echo "000 0 9.99")
        HTTP_CODE=$(echo "$METRICS" | awk "{print \$1}")
        PAGE_SIZE=$(echo "$METRICS" | awk "{print \$2}")
        RESP_TIME=$(echo "$METRICS" | awk "{print \$3}")

        if [[ "$HTTP_CODE" == "200" && "$PAGE_SIZE" -gt 15000 ]]; then
            DOTS=$(echo "$DOMAIN" | tr -cd "." | wc -c)
            BONUS=0
            [[ "$DOTS" -eq 1 ]] && BONUS=50000
            SCORE=$((PAGE_SIZE + BONUS))
            echo "${SCORE} ${DOMAIN} ${PAGE_SIZE} ${RESP_TIME}"
        fi
    ' | sort -rn | head -n 3 || true)

    if [[ -n "$CANDIDATES" ]]; then
        echo ""
        echo "=================================================================="
        echo "        ТОП НАЙДЕННЫХ СОСЕДЕЙ В ПОДСЕТИ (TLS 1.3 + HTTP/2)"
        echo "=================================================================="
        local idx=1
        local -a TOP_DOMAINS=()
        while IFS= read -r line; do
            [[ -z "$line" ]] && continue
            local dom size time_s size_kb
            dom=$(echo "$line" | awk '{print $2}')
            size=$(echo "$line" | awk '{print $3}')
            time_s=$(echo "$line" | awk '{print $4}')
            size_kb=$((size / 1024))
            TOP_DOMAINS+=("$dom")
            printf "  %d) %-30s | Размер: %4d КБ | Отклик: %ss\n" "$idx" "$dom" "$size_kb" "$time_s"
            idx=$((idx + 1))
        done <<< "$CANDIDATES"
        echo "  0) www.microsoft.com              | Резервный глобальный SNI"
        echo "=================================================================="

        local choice=""
        read -rp "Выберите номер SNI [по умолчанию 1 - ${TOP_DOMAINS[0]}]: " choice
        choice="${choice// /}"

        if [[ "$choice" == "0" ]]; then
            FOUND_SNI="www.microsoft.com"
        elif [[ "$choice" =~ ^[1-3]$ ]] && (( choice <= ${#TOP_DOMAINS[@]} )); then
            FOUND_SNI="${TOP_DOMAINS[$((choice - 1))]}"
        else
            FOUND_SNI="${TOP_DOMAINS[0]}"
        fi
        log "Выбран SNI для маскировки: $FOUND_SNI"
    else
        FOUND_SNI="www.microsoft.com"
        warn "Крупные живые соседи в подсети не найдены. Выбран резервный SNI: $FOUND_SNI"
    fi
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