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
