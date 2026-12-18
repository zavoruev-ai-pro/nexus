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

GITHUB_REPO="zavoruev-ai-pro/nexus"
VERSION="2.0.0"
ARCHIVE_NAME="nexus-proxy-v${VERSION}.tar.gz"
TMP_DIR="/tmp/nexus-install-$$"

GREEN='\033[0;32m'
RED='\033[0;31m'
NC='\033[0m'

cleanup() {
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT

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
chmod +x install.sh nexus-cli.sh core/*.py 2>/dev/null || true
./install.sh
