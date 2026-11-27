#!/usr/bin/env bash
# release/ci/import-secrets.sh [--ssh] [--gpg] [--apk] — развернуть секреты
# Gitea Actions в файловой системе джобы. Без флагов импортирует только SSH.
#
# Секреты хранятся в Gitea одной base64-строкой (многострочные значения
# искажаются при передаче через env):
#   REPO_SSH_KEY   — приватный SSH-ключ deploy-пользователя сервера;
#   REPO_GPG_KEY   — приватный GPG-ключ подписи apt (UID 2fa-repo);
#   APK_SIGN_KEY   — приватный RSA-ключ подписи .apk/APKINDEX.
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

SSH=0
GPG=0
APK=0
[ $# -eq 0 ] && SSH=1
while [ $# -gt 0 ]; do
  case "$1" in
    --ssh) SSH=1 ;;
    --gpg) GPG=1 ;;
    --apk) APK=1 ;;
    -h|--help) sed -n '2,/^set -euo/p' "$0" | sed -n 's/^# //p'; exit 0 ;;
    *) echo "usage: $0 [--ssh] [--gpg] [--apk]" >&2; exit 1 ;;
  esac
  shift
done

if [ "$SSH" = 1 ]; then
  [ -n "${REPO_SSH_KEY:-}" ] || { echo "нет REPO_SSH_KEY (base64)" >&2; exit 1; }
  mkdir -p "$HOME/.ssh"
  printf '%s' "$REPO_SSH_KEY" | base64 -d > "$HOME/.ssh/deploy_key"
  chmod 600 "$HOME/.ssh/deploy_key"
  export TWOFA_SSH_ARGS="-i $HOME/.ssh/deploy_key -o IdentitiesOnly=yes -o StrictHostKeyChecking=no -o ConnectTimeout=15 -o BatchMode=yes -p ${REPO_SSH_PORT:-22}"
  echo "deploy key: $HOME/.ssh/deploy_key"
fi

if [ "$GPG" = 1 ]; then
  [ -n "${REPO_GPG_KEY:-}" ] || { echo "нет REPO_GPG_KEY (base64)" >&2; exit 1; }
  printf '%s' "$REPO_GPG_KEY" | base64 -d | gpg --batch --import
  mkdir -p "$REL_ROOT/apt"
  gpg --batch --export "$GPG_KEY_ID" > "$REL_ROOT/apt/2fa-repo.gpg"
  gpg --list-secret-keys "$GPG_KEY_ID"
  echo "gpg key: $GPG_KEY_ID -> $REL_ROOT/apt/2fa-repo.gpg"
fi

if [ "$APK" = 1 ]; then
  [ -n "${APK_SIGN_KEY:-}" ] || { echo "нет APK_SIGN_KEY (base64)" >&2; exit 1; }
  mkdir -p "$HOME/.abuild" "$REL_ROOT/apk"
  printf '%s' "$APK_SIGN_KEY" | base64 -d > "$HOME/.abuild/$APK_KEY_NAME"
  chmod 600 "$HOME/.abuild/$APK_KEY_NAME"
  openssl rsa -in "$HOME/.abuild/$APK_KEY_NAME" -pubout \
    > "$HOME/.abuild/$APK_KEY_NAME.pub" 2>/dev/null
  cp "$HOME/.abuild/$APK_KEY_NAME.pub" "$REL_ROOT/apk/$APK_KEY_NAME.pub"
  echo "apk key: $HOME/.abuild/$APK_KEY_NAME"
fi
