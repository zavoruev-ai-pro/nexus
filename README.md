# `README.md` — Финальная эталонная версия (v2.0.0)

Перед сохранением в `D:\VPN_myProject\Nexus\README.md` убедитесь, что в VS Code выбран формат окончания строк **LF**.

```markdown
# NEXUS-PROXY

[![Release](https://img.shields.io/github/v/release/zavoruev-ai-pro/nexus?style=flat-square&color=blue)](https://github.com/zavoruev-ai-pro/nexus/releases/latest)
[![License](https://img.shields.io/badge/license-MIT-green?style=flat-square)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Ubuntu%2022.04%20%7C%2024.04-orange?style=flat-square)]()
[![Core](https://img.shields.io/badge/Xray%20%2B%203X--UI-v3.10.2-purple?style=flat-square)]()

> **Образовательный проект.** Данный репозиторий создан исключительно в исследовательских и образовательных целях для изучения современных сетевых протоколов (VLESS, REALITY, XHTTP), автоматизации развёртывания Linux-серверов, настройки обратного проксирования Nginx и усиления безопасности VPS. Автор не несёт ответственности за любое использование материалов репозитория в нарушение законодательства вашей страны.

---

## Возможности и архитектура

* **Два современных протокола «из коробки»:**
  * `NEXUS-REALITY-443` — VLESS + TCP + REALITY + Vision (`xtls-rprx-vision`) на порту `443`.
  * `NEXUS-XHTTP-8443` — VLESS + XHTTP + REALITY на порту `8443` для сложных сетевых условий.
* **Автоматическая маскировка (SNI / Decoy):**
  * Поддержка собственного домена/поддомена с автоматическим выпуском SSL-сертификата Let's Encrypt (`--webroot` + автопродление) и локальной веб-заглушкой Nginx (`127.0.0.1:8444`).
  * Режим работы без домена (по IP) с выбором проверенного внешнего SNI.
* **Единая подписка (`nexus-sub`):**
  * Автоматически распознаёт клиентское приложение по `User-Agent` и отдаёт готовый профиль в нужном формате (Base64-ссылки для **Happ**, **v2rayNG**, **Streisand**; JSON-конфигурация Sing-box с умной маршрутизацией локальных доменов `.kz` и `.ru` напрямую для **Hiddify**, **Karing**, **NekoBox**).
* **Полная синхронизация с 3X-UI `v3.10.2`:**
  * Скрипт автоматически регистрирует клиентов с актуальной схемой данных (`tgId: 0`, `target`), синхронизирует базу `x-ui.db` и рабочий `config.json` Xray без необходимости ручного сохранения через веб-интерфейс.
* **Безопасность по умолчанию:**
  * Генерация случайного логина панели (`nx_xxxxxxxx`), сложного пароля и секретного базового пути.
  * Преднастроенный файрвол UFW (`default deny incoming`) и защита SSH от перебора паролей через Fail2ban.

---

## Рекомендуемые клиентские приложения

Для стабильной работы с **Xray-core v26.10+** (включая поддержку постквантового обмена ключами `X25519MLKEM768` и транспорта `XHTTP`) используйте актуальные версии клиентов:

| Платформа | Клиент | Поддержка протоколов | Примечание |
| :--- | :--- | :--- | :--- |
| **Android / iOS** | **Happ** (актуальная версия из Google Play / App Store) | `REALITY (443)` + `XHTTP (8443)` | **Рекомендуемый клиент.** Полная поддержка единой подписки и обоих протоколов «из коробки». |
| **iOS / macOS** | **Streisand** (актуальная версия) | `REALITY (443)` + `XHTTP (8443)` | Поддерживает оба протокола; для локальной маршрутизации `.kz`/`.ru` используйте встроенные правила. |
| **Windows / Linux / macOS** | **v2rayN** (v7.10+ с ядром **Xray**) | `REALITY (443)` + `XHTTP (8443)` | **Рекомендуемый клиент для ПК.** Убедитесь, что в настройках выбран движок `Xray`. |
| **Android / iOS / ПК** | **Hiddify / Karing** (на базе `sing-box 1.14.5+`) | Только `REALITY (443)` | Устаревшие версии на базе `sing-box < 1.14.5` не смогут подключиться к REALITY. Транспорт `XHTTP` не поддерживается ядром `sing-box`. |
| **Роутеры / ПК** | **Mihomo / FlClash / Stash** | Только `REALITY (443)` | Используйте актуальные версии ядра Mihomo. |

---

## Системные требования

* **ОС:** Чистая Ubuntu 22.04 LTS или Ubuntu 24.04 LTS (x86_64).
* **Права:** Пользователь `root` или учётная запись с правами `sudo`.
* **Домен (опционально):** A-запись поддомена должна указывать на IP-адрес сервера (в Cloudflare должен быть включён режим **DNS Only / серое облако**).

---

## Быстрая установка

Подключитесь к серверу по SSH и запустите установку одной командой (работает и под `root`, и под пользователем с правами `sudo`):

```bash
sudo bash -c 'bash <(curl -fsSL https://raw.githubusercontent.com/zavoruev-ai-pro/nexus/main/quick-install.sh)'
```

Или скачайте и запустите релиз вручную:

```bash
wget -O nexus-proxy.tar.gz https://github.com/zavoruev-ai-pro/nexus/releases/download/v2.0.0/nexus-proxy-v2.0.0.tar.gz
tar -xzf nexus-proxy.tar.gz
sudo bash install.sh
```

После завершения установки выполните команду `sudo nexus` для вызова интерактивного меню управления и просмотра QR-кодов.

---

## Защита чистого сервера (Hardening)

После первой установки рекомендуется перевести администрирование сервера на обычного `sudo`-пользователя с входом строго по SSH-ключу.

### 1. Создание пользователя с правами `sudo` (на сервере)

```bash
adduser nexusadmin
usermod -aG sudo nexusadmin
groups nexusadmin

mkdir -p /home/nexusadmin/.ssh
chmod 700 /home/nexusadmin/.ssh
touch /home/nexusadmin/.ssh/authorized_keys
chmod 600 /home/nexusadmin/.ssh/authorized_keys
chown -R nexusadmin:nexusadmin /home/nexusadmin/.ssh
```

### 2. Генерация и копирование SSH-ключа (на вашем ПК в PowerShell)

Если вы используете отдельный ключ для сервера:

```powershell
ssh-keygen -t ed25519 -f $env:USERPROFILE\.ssh\id_ed25519_nexus
Get-Content $env:USERPROFILE\.ssh\id_ed25519_nexus.pub | ssh nexusadmin@ВАШ_IP_СЕРВЕРА "cat >> ~/.ssh/authorized_keys"
```

### 3. Отключение входа `root` и парольной аутентификации (на сервере)

Убедитесь, что вход под `nexusadmin` по ключу работает (`ssh nexus`), после чего создайте конфигурацию усиления SSH:

```bash
sudo tee /etc/ssh/sshd_config.d/99-hardening.conf > /dev/null << 'EOF'
PermitRootLogin no
PasswordAuthentication no
PubkeyAuthentication yes
ChallengeResponseAuthentication no
UsePAM yes
MaxAuthTries 3
EOF
sudo sshd -t && sudo systemctl restart ssh
```

> **Примечание при переустановке ОС:** Если вы переустановили систему на том же IP-адресе, перед первым подключением удалите старый отпечаток сервера на вашем ПК командой `ssh-keygen -R ВАШ_IP_СЕРВЕРА`.

---

## Доступ к панели 3X-UI через SSH-туннель

Чтобы скрыть веб-панель 3X-UI от внешних сканеров, закройте порт `2053` в UFW и используйте локальный SSH-туннель.

### 1. Закрытие порта `2053` на сервере

```bash
sudo ufw delete allow 2053/tcp
sudo ufw status
```

### 2. Настройка алиасов в `~/.ssh/config` на вашем ПК

Добавьте в файл `C:\Users\ВАШ_ПОЛЬЗОВАТЕЛЬ\.ssh\config` (или `~/.ssh/config` в Linux/macOS):

```text
Host nexus
    HostName ВАШ_IP_СЕРВЕРА
    User nexusadmin
    IdentityFile ~/.ssh/id_ed25519_nexus

Host nexus-panel
    HostName ВАШ_IP_СЕРВЕРА
    User nexusadmin
    IdentityFile ~/.ssh/id_ed25519_nexus
    LocalForward 2053 127.0.0.1:2053
    SessionType none
    ForkAfterAuthentication yes
```

### 3. Открытие панели в браузере

1. Запустите туннель на ПК:
   ```bash
   ssh nexus-panel
   ```
2. Откройте в браузере локальный адрес (подставив секретный путь `PANEL_PATH` из меню `sudo nexus`):
   ```text
   http://127.0.0.1:2053/ваш_секретный_путь
   ```

---

## Управление и диагностика

* Вызов меню управления и QR-кодов: `sudo nexus`
* Проверка статуса служб:
  ```bash
  sudo systemctl status x-ui nexus-sub nginx fail2ban --no-pager
  ```
* Проверка активных клиентов в рабочем конфиге Xray:
  ```bash
  sudo grep -E '"id":|"email":' /usr/local/x-ui/bin/config.json
  ```
```
