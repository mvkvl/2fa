#!/usr/bin/env bash
# release/apk/index.sh — серверный индексатор Alpine-репозитория 2fa.
# Устанавливается как /usr/local/bin/2fa-apk-index и вызывается по SSH.
#
# Раскладка:
#   <root>/<suite>/<arch>/<pkg>-<ver>-r<rev>.apk
#   <root>/<suite>/<arch>/APKINDEX.tar.gz
#
# Подпись APKINDEX делает CI (abuild-sign), не этот скрипт.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -f "$HERE/../settings.env" ]; then
  # shellcheck source=../settings.env
  source "$HERE/../settings.env"
fi

ROOT="${1:-${APK_DIR:-/opt/2fa/apk}}"
SUITES="${TWOFA_APK_SUITES:-${APK_SUITES:-stable}}"
ARCHES="${TWOFA_APK_ARCHES:-${APK_ARCHES:-x86_64 aarch64}}"
PACKAGES="${TWOFA_APK_PACKAGES:-${APK_PACKAGES:-2fa}}"
KEEP_CUR_REVS="${KEEP_CUR_REVS:-3}"
KEEP_PREV_VERS="${KEEP_PREV_VERS:-2}"

if command -v apk.static >/dev/null 2>&1; then
  APK=apk.static
elif command -v apk >/dev/null 2>&1; then
  APK=apk
else
  echo "нужен apk.static или apk (apk-tools)" >&2
  exit 1
fi

prune_dir() {
  local dir="$1" pkg f b ver rev n i k
  local files=() vers=() revs=() keep=""
  [ -d "$dir" ] || return 0

  for pkg in $PACKAGES; do
    files=()
    shopt -s nullglob
    files=( "$dir/${pkg}-"*.apk )
    shopt -u nullglob
    [ ${#files[@]} -gt 0 ] || continue

    vers=()
    for f in "${files[@]}"; do
      b="${f##*/}"; b="${b#${pkg}-}"
      [[ "$b" =~ ^(.+)-r([0-9]+)\.apk$ ]] || continue
      vers+=("${BASH_REMATCH[1]}")
    done
    mapfile -t vers < <(printf '%s\n' "${vers[@]}" | sort -uV -r)

    keep=""
    for i in "${!vers[@]}"; do
      ver="${vers[$i]}"
      revs=()
      for f in "${files[@]}"; do
        b="${f##*/}"; b="${b#${pkg}-}"
        [[ "$b" =~ ^(.+)-r([0-9]+)\.apk$ ]] || continue
        [ "${BASH_REMATCH[1]}" = "$ver" ] && revs+=("${BASH_REMATCH[2]}")
      done
      mapfile -t revs < <(printf '%s\n' "${revs[@]}" | sort -nu -r)
      if [ "$i" -eq 0 ]; then n="$KEEP_CUR_REVS"; else n=1; fi
      [ "$i" -le "$KEEP_PREV_VERS" ] || break
      k=0
      for rev in "${revs[@]}"; do
        [ "$k" -lt "$n" ] || break
        keep+=" ${pkg}-${ver}-r${rev}"
        k=$((k + 1))
      done
    done

    for f in "${files[@]}"; do
      b="${f##*/}"; b="${b%.apk}"
      case " $keep " in
        *" $b "*) ;;
        *) rm -f "$f" ;;
      esac
    done
  done
}

for suite in $SUITES; do
  for arch in $ARCHES; do
    dir="$ROOT/$suite/$arch"
    [ -d "$dir" ] || continue
    prune_dir "$dir"
    shopt -s nullglob
    apks=( "$dir"/*.apk )
    shopt -u nullglob
    if [ ${#apks[@]} -eq 0 ]; then
      echo "apk index: $suite/$arch — нет пакетов, пропуск"
      continue
    fi
    ( cd "$dir" && "$APK" index --allow-untrusted \
        --output APKINDEX.tar.gz --rewrite-arch "$arch" ./*.apk >/dev/null )
    echo "apk index: $suite/$arch ok"
  done
done
