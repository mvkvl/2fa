#!/usr/bin/env bash
# generate.sh — сгенерировать ключи подписи 2fa.
#
#   ./keys/generate.sh            — создать отсутствующие ключи
#   ./keys/generate.sh --force    — пересоздать ключи с нуля (необратимо)
#   ./keys/generate.sh --out DIR  — каталог для приватных файлов
#
# SSH-ключ не нужен: публикация идёт через S3 + repo-pub. Нужны только
# GPG-ключ apt (2fa-repo) и RSA-ключ apk (2fa-apk.rsa).
#
# Требования: gpg, openssl, base64.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REL_ROOT="$(cd "$HERE/.." && pwd)"
OUT="$HERE"
FORCE=0

usage() {
  sed -n '2,/^set -euo/p' "$0" | sed 's/^# \{0,1\}//' | sed '/^$/d'
}

while [ $# -gt 0 ]; do
  case "$1" in
    --force) FORCE=1 ;;
    --out)
      [ $# -ge 2 ] || { echo "generate.sh: для --out нужен каталог" >&2; exit 2; }
      OUT="$2"
      shift
      ;;
    -h | --help) usage; exit 0 ;;
    *) echo "generate.sh: неизвестный аргумент: $1" >&2; exit 2 ;;
  esac
  shift
done

die() { echo "generate.sh: $*" >&2; exit 1; }

for c in gpg openssl base64; do
  command -v "$c" >/dev/null || die "не найдена команда: $c"
done

umask 077
mkdir -p "$OUT" "$REL_ROOT/apt" "$REL_ROOT/apk"

if [ "$FORCE" = 1 ]; then
  echo "generate.sh: --force, удаляю старые ключи в $OUT" >&2
  rm -rf "$OUT/gpg" \
    "$OUT/2fa-repo.asc" "$OUT/2fa-repo.gpg" "$OUT/2fa-repo.asc.pub" \
    "$OUT/2fa-apk.rsa" "$OUT/2fa-apk.rsa.pub" "$OUT/secrets.env"
fi

# ── GPG (apt) ───────────────────────────────────────────────────────────────

export GNUPGHOME="$OUT/gpg"
mkdir -p "$GNUPGHOME"
chmod 700 "$GNUPGHOME"

if gpg --batch --list-secret-keys --with-colons 2>/dev/null | grep -q '^sec:'; then
  echo "generate.sh: GPG-ключ уже есть в $GNUPGHOME"
else
  echo "generate.sh: генерирую GPG-ключ 2fa-repo (rsa4096, sign-only, без пароля)"
  gpg --batch --pinentry-mode loopback --passphrase '' \
    --quick-generate-key '2fa-repo <repo@2fa.invalid>' rsa4096 sign 0
fi

gpg --batch --armor --export-secret-keys >"$OUT/2fa-repo.asc"
gpg --batch --export >"$OUT/2fa-repo.gpg"
gpg --batch --armor --export >"$OUT/2fa-repo.asc.pub"
fpr="$(gpg --batch --with-colons --list-keys 2>/dev/null | awk -F: '/^fpr:/ {print $10; exit}')"
[ -n "$fpr" ] || die "не удалось определить fingerprint GPG-ключа"

# ── RSA (apk) ───────────────────────────────────────────────────────────────

if [ -f "$OUT/2fa-apk.rsa" ]; then
  echo "generate.sh: RSA-ключ apk уже есть"
else
  echo "generate.sh: генерирую RSA-ключ 2fa-apk.rsa (4096)"
  openssl genrsa -out "$OUT/2fa-apk.rsa" 4096
fi
openssl rsa -in "$OUT/2fa-apk.rsa" -pubout -out "$OUT/2fa-apk.rsa.pub" 2>/dev/null
openssl rsa -in "$OUT/2fa-apk.rsa" -noout -check >/dev/null

# ── публичные ключи в репозиторий ───────────────────────────────────────────

install -m 0644 "$OUT/2fa-repo.gpg" "$REL_ROOT/apt/2fa-repo.gpg"
install -m 0644 "$OUT/2fa-repo.asc.pub" "$REL_ROOT/apt/2fa-repo.asc"
install -m 0644 "$OUT/2fa-apk.rsa.pub" "$REL_ROOT/apk/2fa-apk.rsa.pub"

# ── secrets.env (base64, одна строка) ───────────────────────────────────────

b64() { base64 <"$1" | tr -d '\n'; }
REPO_GPG_KEY_B64="$(b64 "$OUT/2fa-repo.asc")"
APK_SIGN_KEY_B64="$(b64 "$OUT/2fa-apk.rsa")"

printf '%s' "$REPO_GPG_KEY_B64" | base64 -d | gpg --list-packets >/dev/null 2>&1 ||
  die "REPO_GPG_KEY: base64 не декодируется в GPG-ключ"
[ -s "$OUT/2fa-apk.rsa.pub" ] || die "нет публичного ключа apk"

cat >"$OUT/secrets.env" <<EOF
# Gitea Actions → Settings → Secrets. Значения — base64 одной строкой.
REPO_GPG_KEY=$REPO_GPG_KEY_B64
APK_SIGN_KEY=$APK_SIGN_KEY_B64
EOF
chmod 600 "$OUT/secrets.env"

echo
echo "Готово."
echo "  GPG fingerprint: $fpr"
echo "  GPG secret:      $OUT/2fa-repo.asc"
echo "  GPG public:      $REL_ROOT/apt/2fa-repo.gpg ($REL_ROOT/apt/2fa-repo.asc)"
echo "  APK secret:      $OUT/2fa-apk.rsa"
echo "  APK public:      $REL_ROOT/apk/2fa-apk.rsa.pub"
echo "  Secrets:         $OUT/secrets.env (0600)"
echo
echo "Дальше:"
echo "  1) Gitea → slink/2fa → Settings → Actions → Secrets:"
echo "     REPO_GPG_KEY  = $(printf '%s' "$REPO_GPG_KEY_B64" | cut -c1-12)…"
echo "     APK_SIGN_KEY  = $(printf '%s' "$APK_SIGN_KEY_B64" | cut -c1-12)…"
echo "     (полные значения — в secrets.env)"
echo "  2) Уберите из секретов REPO_SSH_KEY и PACKAGES_TOKEN: они больше не нужны."
echo "  3) Сохраните $OUT в защищённом месте: без приватных ключей нельзя"
echo "     подписывать новые релизы, а смена ключей ломает обновления у клиентов."
