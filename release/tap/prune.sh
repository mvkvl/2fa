#!/usr/bin/env bash
# release/tap/prune.sh — серверная ротация tap-архивов 2fa.
# Устанавливается как /usr/local/bin/2fa-prune-tap.
# Текущая версия — до 3 ревизий, две предыдущие — по одной ревизии.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -f "$HERE/../settings.env" ]; then
  # shellcheck source=../settings.env
  source "$HERE/../settings.env"
fi

ROOT="${1:-${TAP_DIR:-/opt/2fa/tap}}"
PACKAGES="${TWOFA_TAP_PACKAGES:-${TAP_PACKAGES:-2fa 2fa-gui}}"
KEEP_CUR_REVS="${KEEP_CUR_REVS:-3}"
KEEP_PREV_VERS="${KEEP_PREV_VERS:-2}"
[ -d "$ROOT" ] || exit 0

for pkg in $PACKAGES; do
  versions=()
  shopt -s nullglob
  files=( "$ROOT/${pkg}-"[0-9]*"-darwin-"*.tar.gz )
  shopt -u nullglob
  [ ${#files[@]} -gt 0 ] || continue

  for f in "${files[@]}"; do
    base="${f##*/}"
    rest="${base#${pkg}-}"
    ver="${rest%%-darwin-*}"
    versions+=("$ver")
  done
  mapfile -t versions < <(printf '%s\n' "${versions[@]}" | sort -uV -r)

  groups=()
  for ver in "${versions[@]}"; do
    grp="$(printf '%s' "$ver" | awk -F. '{print $1"."$2"."$3}')"
    groups+=("$grp")
  done
  mapfile -t groups < <(printf '%s\n' "${groups[@]}" | sort -uV -r)

  keep=()
  for i in "${!groups[@]}"; do
    grp="${groups[$i]}"
    revs=()
    for ver in "${versions[@]}"; do
      if printf '%s\n' "$ver" | grep -Eq "^${grp}(\.[0-9]+)?$"; then
        revs+=("$ver")
      fi
    done
    mapfile -t revs < <(printf '%s\n' "${revs[@]}" | sort -uV -r)
    if [ "$i" -eq 0 ]; then n="$KEEP_CUR_REVS"; else n=1; fi
    [ "$i" -le "$KEEP_PREV_VERS" ] || break
    k=0
    for ver in "${revs[@]}"; do
      [ "$k" -lt "$n" ] || break
      keep+=("$ver")
      k=$((k + 1))
    done
  done

  for f in "${files[@]}"; do
    base="${f##*/}"
    rest="${base#${pkg}-}"
    ver="${rest%%-darwin-*}"
    found=0
    for k in "${keep[@]}"; do
      [ "$k" = "$ver" ] && { found=1; break; }
    done
    if [ "$found" = 0 ]; then
      rm -f "$f" "$f.sha256"
    fi
  done
done
echo "tap prune: ok"
