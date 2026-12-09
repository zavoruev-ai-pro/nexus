#!/usr/bin/env bash
set -euo pipefail

GITHUB_REPO="zavoruev-ai-pro/nexus-proxy"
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
