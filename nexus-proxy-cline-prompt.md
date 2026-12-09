# Промпт для Cline: Развертывание проекта NEXUS-PROXY (v2.0.0)

Создай в текущей рабочей директории проект "nexus-proxy" (v2.0.0) для автоматического развертывания шлюза маршрутизации трафика (3X-UI, Nginx + Let's Encrypt TLS и HTTP-сервер конфигураций).

ИНСТРУКЦИЯ ПО ВЫПОЛНЕНИЮ:
- Используй логин или URL репозитория GitHub: https://github.com/zavoruev-ai-pro/nexus.git (если здесь все еще написано YOUR_GITHUB_USER, сначала спроси у меня мой логин или ссылку на репозиторий, иначе извлеки мой GitHub username и сразу приступай к созданию файлов).
- Не трать запросы на исследование пустой директории — сразу создай все 8 файлов ниже с точным содержимым, подставив мой логин вместо YOUR_GITHUB_USER.
- После создания файлов выдай права на исполнение для скриптов (если ОС Linux/macOS), инициализируй git (git init, git branch -M main), сделай первый коммит "Release v2.0.0" и остановись, спросив у меня подтверждение перед привязкой remote, выполнением git push и созданием тега v2.0.0.

=== ФАЙЛ 1: .github/workflows/release.yml ===
name: Build and Publish Release

on:
  push:
    tags:
      - 'v*'

permissions:
  contents: write

jobs:
  release:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout repository
        uses: actions/checkout@v4

      - name: Extract tag version
        id: get_version
        run: |
          TAG_NAME=${GITHUB_REF#refs/tags/}
          CLEAN_VERSION=${TAG_NAME#v}
          echo "tag=${TAG_NAME}" >> $GITHUB_OUTPUT
          echo "version=${CLEAN_VERSION}" >> $GITHUB_OUTPUT

      - name: Sync version in scripts
        run: |
          sed -i "s/^VERSION=.*/VERSION=\"${{ steps.get_version.outputs.version }}\"/" build.sh
          sed -i "s/^VERSION=.*/VERSION=\"${{ steps.get_version.outputs.version }}\"/" quick-install.sh

      - name: Build release archive and SHA256SUMS
        run: |
          chmod +x build.sh
          ./build.sh

      - name: Create GitHub Release
        uses: softprops/action-gh-release@v2
        with:
          tag_name: ${{ steps.get_version.outputs.tag }}
          name: Release ${{ steps.get_version.outputs.tag }}
          generate_release_notes: true
          files: |
            dist/nexus-proxy-v${{ steps.get_version.outputs.version }}.tar.gz
            dist/SHA256SUMS

=== ФАЙЛ 2: build.sh ===
#!/usr/bin/env bash
set -euo pipefail

APP_NAME="nexus-proxy"
VERSION="2.0.0"
DIST_DIR="./dist"
ARCHIVE_NAME="${APP_NAME}-v${VERSION}.tar.gz"

echo "[*] Сборка релиза ${APP_NAME} v${VERSION}..."

rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"

tar -czf "${DIST_DIR}/${ARCHIVE_NAME}" \
    install.sh \
    core/sub_server.py \
    core/nexus-cli.sh \
    systemd/nexus-sub.service

cd "$DIST_DIR"
sha256sum "$ARCHIVE_NAME" > SHA256SUMS
cd ..

echo "[+] Сборка завершена! Файлы готовы в папке ${DIST_DIR}/:"
ls -lh "$DIST_DIR"

=== ФАЙЛ 3: quick-install.sh ===
#!/usr/bin/env bash
set -euo pipefail

GITHUB_REPO="YOUR_GITHUB_USER/nexus-proxy"
VERSION="2.0.0"
ARCHIVE_NAME="nexus-proxy-v${VERSION}.tar.gz"
TMP_DIR="/tmp/nexus-install-$$"

GREEN='\033[0;32m'
RED='\033[0;31m'
NC='\033[0m'

echo -e "${GREEN}[NEXUS] Загрузка релиза v${VERSION} с GitHub...${NC}"

[[ $EUID -ne 0 ]] && { echo -e "${RED}Ошибка: запустите от имени root (sudo -i)${NC}"; exit 1; }

mkdir -p "$TMP_DIR"
cd "$TMP_DIR"

BASE_URL="https://github.com/${GITHUB_REPO}/releases/download/v${VERSION}"

curl -fsSL "${BASE_URL}/${ARCHIVE_NAME}" -o "$ARCHIVE_NAME" || {
    echo -e "${RED}Не удалось скачать архив релиза. Проверьте имя репозитория в quick-install.sh${NC}"
    exit 1
}
curl -fsSL "${BASE_URL}/SHA256SUMS" -o SHA256SUMS

echo -e "${GREEN}[NEXUS] Проверка контрольной суммы SHA256...${NC}"
sha256sum -c SHA256SUMS

echo -e "${GREEN}[NEXUS] Распаковка и запуск основного установщика...${NC}"
tar -xzf "$ARCHIVE_NAME"
chmod +x install.sh core/*.sh core/*.py
./install.sh

rm -rf "$TMP_DIR"

=== ФАЙЛ 4: install.sh ===
#!/usr/bin/env bash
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

=== ФАЙЛ 5: core/sub_server.py ===
#!/usr/bin/env python3
import base64
import json
from http.server import BaseHTTPRequestHandler, HTTPServer

CONFIG_PATH = "/opt/nexus-proxy/config.env"

def load_env():
    env = {}
    with open(CONFIG_PATH) as f:
        for line in f:
            if "=" in line:
                k, v = line.strip().split("=", 1)
                env[k] = v.strip('"')
    return env

def build_singbox_config(env):
    server_addr = env["USER_DOMAIN"] if env.get("USE_HTTPS") == "true" and env.get("USER_DOMAIN") else env["SERVER_IP"]
    config = {
        "log": {"level": "warn", "timestamp": True},
        "dns": {
            "servers": [
                {"tag": "remote-dns", "address": "https://1.1.1.1/dns-query", "detour": "proxy"},
                {"tag": "local-dns", "address": "local", "detour": "direct"}
            ],
            "rules": [
                {"outbound": ["any"], "server": "local-dns"},
                {"domain_suffix": [".kz", ".ru", ".by", ".uz", ".local"], "server": "local-dns"},
                {"geosite": ["category-gov-ru", "yandex", "mailru"], "server": "local-dns"}
            ],
            "final": "remote-dns",
            "strategy": "prefer_ipv4"
        },
        "inbounds": [
            {
                "type": "tun",
                "tag": "tun-in",
                "inet4_address": "172.19.0.1/30",
                "auto_route": True,
                "strict_route": True,
                "sniff": True
            }
        ],
        "outbounds": [
            {
                "type": "selector",
                "tag": "proxy",
                "outbounds": ["auto", "NEXUS-REALITY", "NEXUS-XHTTP", "direct"],
                "default": "auto"
            },
            {
                "type": "urltest",
                "tag": "auto",
                "outbounds": ["NEXUS-REALITY", "NEXUS-XHTTP"],
                "url": "https://www.gstatic.com/generate_204",
                "interval": "3m"
            },
            {
                "type": "vless",
                "tag": "NEXUS-REALITY",
                "server": server_addr,
                "server_port": 443,
                "uuid": env["USER_UUID"],
                "flow": "xtls-rprx-vision",
                "tls": {
                    "enabled": True,
                    "server_name": env["SNI"],
                    "utls": {"enabled": True, "fingerprint": "chrome"},
                    "reality": {
                        "enabled": True,
                        "public_key": env["PUB_KEY"],
                        "short_id": env["SHORT_ID"]
                    }
                }
            },
            {
                "type": "vless",
                "tag": "NEXUS-XHTTP",
                "server": server_addr,
                "server_port": 8443,
                "uuid": env["USER_UUID"],
                "transport": {
                    "type": "http",
                    "path": env["XHTTP_PATH"]
                },
                "tls": {
                    "enabled": True,
                    "server_name": env["SNI"],
                    "utls": {"enabled": True, "fingerprint": "chrome"},
                    "reality": {
                        "enabled": True,
                        "public_key": env["PUB_KEY"],
                        "short_id": env["SHORT_ID"]
                    }
                }
            },
            {"type": "direct", "tag": "direct"},
            {"type": "block", "tag": "block"},
            {"type": "dns", "tag": "dns-out"}
        ],
        "route": {
            "rules": [
                {"protocol": "dns", "outbound": "dns-out"},
                {"ip_is_private": True, "outbound": "direct"},
                {"domain_suffix": [".kz", ".ru", ".by", ".uz", ".local", "kaspi.kz", "egov.kz", "halykbank.kz", "sberbank.ru", "gosuslugi.ru"], "outbound": "direct"},
                {"geoip": ["kz", "ru", "private"], "outbound": "direct"},
                {"geosite": ["category-gov-ru", "yandex", "mailru"], "outbound": "direct"}
            ],
            "final": "proxy",
            "auto_detect_interface": True
        }
    }
    return json.dumps(config, indent=2, ensure_ascii=False)

def build_clash_config(env):
    server_addr = env["USER_DOMAIN"] if env.get("USE_HTTPS") == "true" and env.get("USER_DOMAIN") else env["SERVER_IP"]
    return f"""port: 7890
socks-port: 7891
allow-lan: false
mode: rule
log-level: warning
dns:
  enable: true
  enhanced-mode: fake-ip
  nameserver:
    - 1.1.1.1
    - 8.8.8.8
  nameserver-policy:
    '+.kz': system
    '+.ru': system

proxies:
  - name: "NEXUS-REALITY"
    type: vless
    server: {server_addr}
    port: 443
    uuid: {env["USER_UUID"]}
    network: tcp
    tls: true
    udp: true
    flow: xtls-rprx-vision
    servername: {env["SNI"]}
    reality-opts:
      public-key: {env["PUB_KEY"]}
      short-id: {env["SHORT_ID"]}
    client-fingerprint: chrome

proxy-groups:
  - name: "NEXUS-PROXY"
    type: select
    proxies:
      - "NEXUS-REALITY"
      - DIRECT

rules:
  - DOMAIN-SUFFIX,kz,DIRECT
  - DOMAIN-SUFFIX,ru,DIRECT
  - DOMAIN-SUFFIX,by,DIRECT
  - DOMAIN-SUFFIX,uz,DIRECT
  - GEOIP,KZ,DIRECT,no-resolve
  - GEOIP,RU,DIRECT,no-resolve
  - GEOIP,PRIVATE,DIRECT,no-resolve
  - MATCH,NEXUS-PROXY
"""

def build_base64_links(env):
    server_addr = env["USER_DOMAIN"] if env.get("USE_HTTPS") == "true" and env.get("USER_DOMAIN") else env["SERVER_IP"]
    l1 = f"vless://{env['USER_UUID']}@{server_addr}:443?type=tcp&security=reality&pbk={env['PUB_KEY']}&fp=chrome&sni={env['SNI']}&sid={env['SHORT_ID']}&spx=%2F&flow=xtls-rprx-vision#NEXUS-REALITY"
    l2 = f"vless://{env['USER_UUID']}@{server_addr}:8443?type=xhttp&path={env['XHTTP_PATH']}&mode=auto&security=reality&pbk={env['PUB_KEY']}&fp=chrome&sni={env['SNI']}&sid={env['SHORT_ID']}&spx=%2F#NEXUS-XHTTP"
    raw = f"{l1}\n{l2}".encode("utf-8")
    return base64.b64encode(raw).decode("utf-8")

class SubHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        env = load_env()
        expected_path = f"/sub/{env['SUB_TOKEN']}"
        if self.path != expected_path:
            self.send_response(404)
            self.end_headers()
            self.wfile.write(b"Not Found")
            return

        ua = self.headers.get("User-Agent", "").lower()
        self.send_response(200)
        self.send_header("Profile-Title", "NEXUS PROXY")
        self.send_header("Profile-Update-Interval", "12")

        if any(k in ua for k in ["hiddify", "sing-box", "karing", "happ", "nekobox"]):
            body = build_singbox_config(env).encode("utf-8")
            self.send_header("Content-Type", "application/json; charset=utf-8")
        elif any(k in ua for k in ["clash", "flclash", "mihomo", "stash"]):
            body = build_clash_config(env).encode("utf-8")
            self.send_header("Content-Type", "text/yaml; charset=utf-8")
        else:
            body = build_base64_links(env).encode("utf-8")
            self.send_header("Content-Type", "text/plain; charset=utf-8")

        self.end_headers()
        self.wfile.write(body)

    def log_message(self, format, *args):
        return

if __name__ == "__main__":
    env = load_env()
    bind_host = "127.0.0.1" if env.get("USE_HTTPS") == "true" else "0.0.0.0"
    port = int(env.get("INTERNAL_SUB_PORT", 2096))
    server = HTTPServer((bind_host, port), SubHandler)
    server.serve_forever()

=== ФАЙЛ 6: core/nexus-cli.sh ===
#!/usr/bin/env bash
source /opt/nexus-proxy/config.env

if [[ "$USE_HTTPS" == "true" && -n "$USER_DOMAIN" ]]; then
    SUB_URL="https://${USER_DOMAIN}:${SUB_PORT}/sub/${SUB_TOKEN}"
    CONN_HOST="$USER_DOMAIN"
else
    SUB_URL="http://${SERVER_IP}:${SUB_PORT}/sub/${SUB_TOKEN}"
    CONN_HOST="$SERVER_IP"
fi

VLESS_LINK="vless://${USER_UUID}@${CONN_HOST}:443?type=tcp&security=reality&pbk=${PUB_KEY}&fp=chrome&sni=${SNI}&sid=${SHORT_ID}&spx=%2F&flow=xtls-rprx-vision#NEXUS-REALITY"

show_info() {
    clear
    echo "===================================================="
    echo "            ПАНЕЛЬ УПРАВЛЕНИЯ NEXUS-PROXY           "
    echo "===================================================="
    echo -e "Веб-интерфейс: http://${SERVER_IP}:${PANEL_PORT}${PANEL_PATH}"
    echo -e "Логин:         ${PANEL_USER}"
    echo -e "Пароль:        ${PANEL_PASS}"
    echo "----------------------------------------------------"
    echo "ЕДИНАЯ ПОДПИСКА (с раздельной маршрутизацией):"
    echo "$SUB_URL"
    echo "----------------------------------------------------"
    echo "Прямая ссылка (VLESS REALITY 443):"
    echo "$VLESS_LINK"
    echo "===================================================="
}

while true; do
    show_info
    echo "Выберите действие:"
    echo "1) Показать QR-код для ЕДИНОЙ ПОДПИСКИ"
    echo "2) Показать QR-код для прямой ссылки VLESS"
    echo "3) Перезапустить службы (Ядро, Nginx, Подписка)"
    echo "4) Проверить статус служб"
    echo "5) Проверить продление SSL-сертификата"
    echo "6) Полностью удалить NEXUS-PROXY с сервера"
    echo "0) Выход"
    read -p "Ваш выбор [0-6]: " choice
    case $choice in
        1)
            qrencode -t ANSIUTF8 "$SUB_URL"
            read -p "Нажмите Enter..."
            ;;
        2)
            qrencode -t ANSIUTF8 "$VLESS_LINK"
            read -p "Нажмите Enter..."
            ;;
        3)
            systemctl restart x-ui nexus-sub
            [[ "$USE_HTTPS" == "true" ]] && systemctl restart nginx
            echo "Службы перезапущены."
            sleep 2
            ;;
        4)
            systemctl status x-ui nexus-sub --no-pager | grep -E "Loaded:|Active:"
            read -p "Нажмите Enter..."
            ;;
        5)
            if [[ "$USE_HTTPS" == "true" ]]; then
                certbot renew --dry-run
            else
                echo "HTTPS не настроен (установка без домена)."
            fi
            read -p "Нажмите Enter..."
            ;;
        6)
            read -p "Точно удалить NEXUS-PROXY и все настройки? (y/n): " confirm
            if [[ "$confirm" == "y" ]]; then
                systemctl stop x-ui nexus-sub
                systemctl disable nexus-sub >/dev/null 2>&1 || true
                /usr/local/x-ui/x-ui uninstall -y >/dev/null 2>&1 || true
                rm -rf /opt/nexus-proxy /usr/local/bin/nexus /usr/local/x-ui /etc/systemd/system/nexus-sub.service
                rm -f /etc/nginx/sites-enabled/nexus-sub /etc/nginx/sites-available/nexus-sub
                systemctl reload nginx >/dev/null 2>&1 || true
                systemctl daemon-reload
                echo "Удаление завершено."
                exit 0
            fi
            ;;
        0) exit 0 ;;
        *) echo "Неверный ввод" ;;
    esac
done

=== ФАЙЛ 7: systemd/nexus-sub.service ===
[Unit]
Description=NEXUS-PROXY Smart Subscription Service
After=network.target

[Service]
Type=simple
ExecStart=/usr/bin/python3 /opt/nexus-proxy/sub_server.py
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target

=== ФАЙЛ 8: README.md ===
# NEXUS-PROXY
Автоматическое развертывание личного шлюза маршрутизации трафика одной командой: VLESS REALITY + XHTTP, защита TLS/HTTPS и единая умная подписка с раздельной маршрутизацией.

## Быстрая установка на чистый VPS (Ubuntu 22.04/24.04 или Debian 12)
```bash
bash <(curl -fsSL https://raw.githubusercontent.com/YOUR_GITHUB_USER/nexus-proxy/main/quick-install.sh)
```

## Управление сервером
После установки введите в терминале команду:
```bash
nexus
```
```
