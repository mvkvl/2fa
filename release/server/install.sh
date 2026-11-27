#!/usr/bin/env bash
# release/server/install.sh — установить серверные индексаторы и каталоги 2fa.
# Запускать на repo.slink.ws от root.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REL_ROOT="$(cd "$HERE/.." && pwd)"
DEPLOY_USER="${DEPLOY_USER:-ci-2fa}"
ROOT="${REPO_ROOT:-/opt/2fa}"

[ "$(id -u)" -eq 0 ] || { echo "запусти от root (sudo)" >&2; exit 1; }
id "$DEPLOY_USER" >/dev/null 2>&1 || {
  echo "нет пользователя $DEPLOY_USER. Создай: useradd -m -s /bin/bash $DEPLOY_USER" >&2
  exit 1
}

install -d -m 0755 /usr/local/bin
install -m 0755 "$REL_ROOT/apt/index.sh" /usr/local/bin/2fa-apt-index
install -m 0755 "$REL_ROOT/apk/index.sh" /usr/local/bin/2fa-apk-index
install -m 0755 "$REL_ROOT/tap/prune.sh" /usr/local/bin/2fa-prune-tap

install -d -o "$DEPLOY_USER" -g "$DEPLOY_USER" -m 0755 \
  "$ROOT" "$ROOT/apt" "$ROOT/apt/pool" "$ROOT/apt/dists" \
  "$ROOT/apt/pool/stable/main/2/2fa" "$ROOT/apt/pool/stable/main/2/2fa-gui" \
  "$ROOT/apk" "$ROOT/apk/stable/x86_64" "$ROOT/apk/stable/aarch64" \
  "$ROOT/tap"
chown -R "$DEPLOY_USER:$DEPLOY_USER" "$ROOT"

echo "Установлено:"
echo "  2fa-apt-index, 2fa-apk-index, 2fa-prune-tap -> /usr/local/bin"
echo "  каталоги -> $ROOT (owner $DEPLOY_USER)"
echo
echo "Проверь зависимости сервера:"
echo "  Debian/Ubuntu: apt-get install -y apt-utils rsync openssh-server"
echo "  Alpine index:  apk.static (apk-tools) в PATH"
echo "  Caddy:         см. release/server/Caddyfile"
