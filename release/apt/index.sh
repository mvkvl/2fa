#!/usr/bin/env bash
# release/apt/index.sh — серверный индексатор apt-репозитория 2fa.
# Устанавливается как /usr/local/bin/2fa-apt-index и вызывается по SSH.
#
# Раскладка:
#   <root>/pool/<suite>/main/<letter>/<pkg>/<pkg>_<ver>-<rev>_<arch>.deb
#   <root>/dists/<suite>/main/binary-<arch>/Packages
#   <root>/dists/<suite>/Release
#
# Ротация: текущая версия — до 3 ревизий, две предыдущие — по одной ревизии.
# Подпись Release/InRelease делает CI, не этот скрипт.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -f "$HERE/../settings.env" ]; then
  # shellcheck source=../settings.env
  source "$HERE/../settings.env"
fi

ROOT="${1:-${APT_DIR:-/opt/2fa/apt}}"
SUITES="${TWOFA_SUITES:-${SUITES:-stable}}"
COMPONENT="${COMPONENT:-main}"
POOL="$ROOT/pool"
DISTS="$ROOT/dists"
KEEP_CUR_REVS="${KEEP_CUR_REVS:-3}"
KEEP_PREV_VERS="${KEEP_PREV_VERS:-2}"

command -v apt-ftparchive >/dev/null || { echo "нужен apt-ftparchive (apt-utils)" >&2; exit 1; }
[ -d "$POOL" ] || { echo "нет pool: $POOL" >&2; exit 1; }
mkdir -p "$DISTS"

prune_pool() {
  local suite_dir="$1"
  local all=() pkgs=() files=() vers=() revs=() keep="" f base pkg rest arch vr ver rev n i j k
  mapfile -t all < <(find "$suite_dir" -type f -name '*.deb' -print)
  [ ${#all[@]} -gt 0 ] || return 0

  for f in "${all[@]}"; do
    base="${f##*/}"
    pkgs+=("${base%%_*}")
  done
  mapfile -t pkgs < <(printf '%s\n' "${pkgs[@]}" | sort -u)

  for pkg in "${pkgs[@]}"; do
    files=()
    for f in "${all[@]}"; do
      base="${f##*/}"
      case "$base" in "${pkg}_"*) files+=("$f") ;; esac
    done
    [ ${#files[@]} -gt 0 ] || continue

    vers=()
    for f in "${files[@]}"; do
      base="${f##*/}"
      rest="${base#${pkg}_}"; rest="${rest%.deb}"
      arch="${rest##*_}"; vr="${rest%_*}"
      ver="${vr%-*}"
      vers+=("$ver")
    done
    mapfile -t vers < <(printf '%s\n' "${vers[@]}" | sort -uV -r)

    keep=""
    for i in "${!vers[@]}"; do
      ver="${vers[$i]}"
      revs=()
      for f in "${files[@]}"; do
        base="${f##*/}"
        rest="${base#${pkg}_}"; rest="${rest%.deb}"
        vr="${rest%_*}"
        [ "${vr%-*}" = "$ver" ] && revs+=("${vr##*-}")
      done
      mapfile -t revs < <(printf '%s\n' "${revs[@]}" | sort -nu -r)
      if [ "$i" -eq 0 ]; then n="$KEEP_CUR_REVS"; else n=1; fi
      [ "$i" -le "$KEEP_PREV_VERS" ] || break
      k=0
      for rev in "${revs[@]}"; do
        [ "$k" -lt "$n" ] || break
        keep+=" ${pkg}_${ver}-${rev}"
        k=$((k + 1))
      done
    done

    for f in "${files[@]}"; do
      base="${f##*/}"
      rest="${base#${pkg}_}"; rest="${rest%.deb}"
      vr="${rest%_*}"
      case " $keep " in
        *" ${pkg}_${vr} "*) ;;
        *) rm -f "$f" ;;
      esac
    done
  done
}

for suite in $SUITES; do
  suite_dir="$POOL/$suite"
  [ -d "$suite_dir" ] || continue
  prune_pool "$suite_dir"

  for arch in amd64 arm64; do
    stage="$(mktemp -d)"
    declare -A rel=()
    while IFS= read -r -d '' f; do
      base="${f##*/}"
      ln -s "$f" "$stage/$base"
      rel["$base"]="${f#"$ROOT"/}"
    done < <(find "$suite_dir" -type f \( -name "*_${arch}.deb" -o -name "*_all.deb" \) -print0)

    outdir="$DISTS/$suite/$COMPONENT/binary-$arch"
    mkdir -p "$outdir"
    if [ ${#rel[@]} -eq 0 ]; then
      : > "$outdir/Packages"
    else
      ( cd "$DISTS/$suite" && apt-ftparchive packages "$stage" ) | \
        while IFS= read -r line; do
          case "$line" in
            "Filename: "*) base="${line##*/}"; printf 'Filename: %s\n' "${rel[$base]}" ;;
            *) printf '%s\n' "$line" ;;
          esac
        done > "$outdir/Packages"
    fi
    rm -rf "$stage"
  done

  ( cd "$DISTS/$suite" && apt-ftparchive \
      -o APT::FTPArchive::Release::Origin="2fa" \
      -o APT::FTPArchive::Release::Label="2fa" \
      -o APT::FTPArchive::Release::Suite="$suite" \
      -o APT::FTPArchive::Release::Codename="$suite" \
      -o APT::FTPArchive::Release::Architectures="amd64 arm64" \
      -o APT::FTPArchive::Release::Components="$COMPONENT" \
      -o APT::FTPArchive::Release::Description="2fa package repository" \
      release . > Release.tmp )
  mv "$DISTS/$suite/Release.tmp" "$DISTS/$suite/Release"
  echo "apt index: $suite ok"
done
