#!/usr/bin/env bash
set -u

ENV_FILE="/opt/nexus-proxy/config.env"
if [[ ! -f "$ENV_FILE" ]]; then
    echo "Ошибка: файл конфигурации $ENV_FILE не найден."
    exit 1
fi
source "$ENV_FILE"

if [[ "${USE_HTTPS:-false}" == "true" && -n "${USER_DOMAIN:-}" ]]; then
    HTTPS_PORT="${SUB_PORT:-2087}"
    SUB_URL="https://${USER_DOMAIN}:${HTTPS_PORT}/sub/${SUB_TOKEN}"
    CONN_HOST="$USER_DOMAIN"
else
    SUB_URL="http://${SERVER_IP}/sub/${SUB_TOKEN}"
    CONN_HOST="$SERVER_IP"
fi

ENCODED_XHTTP_PATH=$(python3 -c "import urllib.parse, sys; print(urllib.parse.quote(sys.argv[1], safe=''))" "${XHTTP_PATH:-/}")

VLESS_REALITY_LINK="vless://${USER_UUID}@${CONN_HOST}:443?type=tcp&security=reality&pbk=${PUB_KEY}&fp=chrome&sni=${SNI}&sid=${SHORT_ID}&spx=%2F&flow=xtls-rprx-vision#NEXUS-REALITY"
VLESS_XHTTP_LINK="vless://${USER_UUID}@${CONN_HOST}:8443?type=xhttp&path=${ENCODED_XHTTP_PATH}&mode=auto&security=reality&pbk=${PUB_KEY}&fp=chrome&sni=${SNI}&sid=${SHORT_ID}&spx=%2F#NEXUS-XHTTP"

show_info() {
    clear
    echo "===================================================="
    echo "            ПАНЕЛЬ УПРАВЛЕНИЯ NEXUS-PROXY           "
    echo "===================================================="
    echo -e "Веб-интерфейс: http://${SERVER_IP}:${PANEL_PORT}${PANEL_PATH}"
    echo -e "               (если порт ${PANEL_PORT} закрыт UFW — через SSH-туннель)"
    echo -e "Логин:         ${PANEL_USER}"
    echo -e "Пароль:        ${PANEL_PASS}"
    echo "----------------------------------------------------"
    echo "ЕДИНАЯ ПОДПИСКА (Happ / v2rayN / Hiddify / Mihomo):"
    echo "$SUB_URL"
    echo "----------------------------------------------------"
    echo "1) Прямая ссылка VLESS REALITY (порт 443):"
    echo "$VLESS_REALITY_LINK"
    echo "----------------------------------------------------"
    echo "2) Прямая ссылка VLESS XHTTP (порт 8443):"
    echo "$VLESS_XHTTP_LINK"
    echo "===================================================="
}

while true; do
    show_info
    echo "Выберите действие:"
    echo "1) Показать QR-код для ЕДИНОЙ ПОДПИСКИ"
    echo "2) Показать QR-код для VLESS REALITY (443)"
    echo "3) Показать QR-код для VLESS XHTTP (8443)"
    echo "4) Перезапустить службы (Xray, Nginx, Подписка)"
    echo "5) Проверить статус служб"
    echo "6) Проверить продление SSL-сертификата"
    echo "7) Полностью удалить NEXUS-PROXY с сервера"
    echo "0) Выход"
    read -rp "Ваш выбор [0-7]: " choice
    case $choice in
        1)
            echo ""
            qrencode -t ANSIUTF8 "$SUB_URL"
            read -rp "Нажмите Enter..."
            ;;
        2)
            echo ""
            qrencode -t ANSIUTF8 "$VLESS_REALITY_LINK"
            read -rp "Нажмите Enter..."
            ;;
        3)
            echo ""
            qrencode -t ANSIUTF8 "$VLESS_XHTTP_LINK"
            read -rp "Нажмите Enter..."
            ;;
        4)
            systemctl restart x-ui nexus-sub nginx
            echo "Службы x-ui, nexus-sub и nginx перезапущены."
            sleep 2
            ;;
        5)
            echo ""
            systemctl status x-ui nexus-sub nginx fail2ban --no-pager | grep -E "●|Loaded:|Active:"
            read -rp "Нажмите Enter..."
            ;;
        6)
            echo ""
            if [[ "${USE_HTTPS:-false}" == "true" ]]; then
                certbot renew --dry-run
            else
                echo "HTTPS не настроен (установка выполнена без домена)."
            fi
            read -rp "Нажмите Enter..."
            ;;
        7)
            read -rp "Точно удалить NEXUS-PROXY и все настройки? (y/n): " confirm
            if [[ "$confirm" == "y" || "$confirm" == "Y" ]]; then
                systemctl stop x-ui nexus-sub >/dev/null 2>&1 || true
                systemctl disable nexus-sub >/dev/null 2>&1 || true
                /usr/local/x-ui/x-ui uninstall -y >/dev/null 2>&1 || true
                rm -rf /opt/nexus-proxy /usr/local/bin/nexus /usr/local/x-ui /etc/x-ui /var/www/nexus-decoy /etc/systemd/system/nexus-sub.service
                rm -f /etc/nginx/sites-enabled/nexus-proxy /etc/nginx/sites-available/nexus-proxy /etc/nginx/ssl/selfsigned.*
                systemctl reload nginx >/dev/null 2>&1 || true
                systemctl daemon-reload
                echo "Полное удаление завершено."
                exit 0
            fi
            ;;
        0) exit 0 ;;
        *) echo "Неверный ввод"; sleep 1 ;;
    esac
done
