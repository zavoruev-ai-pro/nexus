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
