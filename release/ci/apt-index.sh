#!/usr/bin/env bash
# release/ci/apt-index.sh <suite> <debdir> [outdir]
#
# Собирает apt-репозиторий в outdir/apt для загрузки в signed:
#   apt/pool/<suite>/main/<letter>/<pkg>/<pkg>_<ver>-<rev>_<arch>.deb
#   apt/dists/<suite>/main/binary-<arch>/Packages[.gz]
#   apt/dists/<suite>/Release, Release.gpg, InRelease
#   apt/2fa-repo.gpg
#
# Старые записи Packages берутся из публичного live-индекса
# ($APT_BASE_URL/dists/<suite>/main/binary-<arch>/Packages); 404 = пусто.
# Подпись — GPG_KEY_ID (ключ импортирует import-secrets.sh --gpg).
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need_cmd apt-ftparchive
need_cmd gpg
need_cmd curl
need_cmd dpkg-deb

SUITE="${1:?usage: apt-index.sh <suite> <debdir> [outdir]}"
DEBDIR="${2:?usage: apt-index.sh <suite> <debdir> [outdir]}"
OUTDIR="${3:-${APT_OUT:-$PWD/out}}"
ARCHES="${APT_ARCHES:-amd64 arm64}"
COMPONENT="${COMPONENT:-main}"

# shellcheck disable=SC2153
case " $SUITES " in *" $SUITE "*) ;; *) echo "SUITE=$SUITE не входит в SUITES='$SUITES'" >&2; exit 1 ;; esac
[ -d "$DEBDIR" ] || { echo "нет каталога с deb: $DEBDIR" >&2; exit 1; }

APT="$OUTDIR/apt"
POOL="$APT/pool/$SUITE/$COMPONENT"
DISTS="$APT/dists/$SUITE"
rm -rf "$APT"
mkdir -p "$POOL" "$DISTS"

# 1. Разложить новые .deb по pool/.
count=0
while IFS= read -r -d '' deb; do
  pkg="$(dpkg-deb -f "$deb" Package)"
  [ -n "$pkg" ] || { echo "не удалось прочитать Package из $deb" >&2; exit 1; }
  letter="${pkg:0:1}"
  install -d "$POOL/$letter/$pkg"
  install -m 0644 "$deb" "$POOL/$letter/$pkg/$(basename "$deb")"
  count=$((count + 1))
done < <(find "$DEBDIR" -type f -name '*.deb' -print0)
[ "$count" -gt 0 ] || { echo "в $DEBDIR нет .deb" >&2; exit 1; }
echo "apt-index: $count deb в pool/$SUITE"

# 2. Все stanza из новых deb (Filename относительно корня apt/).
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
( cd "$APT" && apt-ftparchive packages "pool/$SUITE/$COMPONENT" ) > "$WORK/all.packages"

filter_arch() { # <arch> : stdin -> stanzas arch|all
  awk -v arch="$1" '
    function arch_of(rec,   n, i, lines) {
      n = split(rec, lines, "\n")
      for (i = 1; i <= n; i++)
        if (index(lines[i], "Architecture: ") == 1) return substr(lines[i], 15)
      return ""
    }
    BEGIN { RS = ""; ORS = "\n\n" }
    { a = arch_of($0); if (a == arch || a == "all") print }
  '
}

merge_packages() { # <existing> <new> <out>
  awk '
    function field(rec, name,   n, i, lines) {
      n = split(rec, lines, "\n")
      for (i = 1; i <= n; i++)
        if (index(lines[i], name ": ") == 1) return substr(lines[i], length(name) + 3)
      return ""
    }
    BEGIN { RS = ""; ORS = "\n\n" }
    FILENAME == ARGV[1] {
      k = field($0, "Package") "|" field($0, "Version") "|" field($0, "Architecture")
      nk[k] = 1
      nf[field($0, "Filename")] = 1
      new[++c] = $0
      next
    }
    {
      k = field($0, "Package") "|" field($0, "Version") "|" field($0, "Architecture")
      if (k in nk) next
      if (field($0, "Filename") in nf) next
      old[++o] = $0
    }
    END {
      for (i = 1; i <= o; i++) print old[i]
      for (i = 1; i <= c; i++) print new[i]
    }
  ' "$1" "$2" > "$3"
}

# 3. Packages на каждый arch: существующий live-индекс + новые записи.
for arch in $ARCHES; do
  outdir="$DISTS/main/binary-$arch"
  mkdir -p "$outdir"
  existing="$WORK/existing-$arch.packages"
  url="$APT_BASE_URL/dists/$SUITE/main/binary-$arch/Packages"
  if ! curl -fsS -m 60 -o "$existing" "$url"; then
    : > "$existing"
    echo "apt-index: $arch — существующий Packages не найден (404/ошибка), начинаю с пустого"
  fi
  filter_arch "$arch" < "$WORK/all.packages" > "$WORK/new-$arch.packages"
  merge_packages "$existing" "$WORK/new-$arch.packages" "$outdir/Packages"
  gzip -9n -c "$outdir/Packages" > "$outdir/Packages.gz"
done

# 4. Release: apt-ftparchive считает размеры и хэши Packages[.gz].
( cd "$DISTS" && apt-ftparchive \
    -o APT::FTPArchive::Release::Origin="2fa" \
    -o APT::FTPArchive::Release::Label="2fa" \
    -o APT::FTPArchive::Release::Suite="$SUITE" \
    -o APT::FTPArchive::Release::Codename="$SUITE" \
    -o APT::FTPArchive::Release::Architectures="$ARCHES" \
    -o APT::FTPArchive::Release::Components="$COMPONENT" \
    -o APT::FTPArchive::Release::Description="2fa package repository" \
    release . > Release.tmp )
mv "$DISTS/Release.tmp" "$DISTS/Release"

# 5. Подпись Release.gpg (detached armor) и InRelease (clearsign).
gpg --batch --yes --armor --detach-sign -u "$GPG_KEY_ID" \
  -o "$DISTS/Release.gpg" "$DISTS/Release"
gpg --batch --yes --clearsign -u "$GPG_KEY_ID" \
  -o "$DISTS/InRelease" "$DISTS/Release"

# 6. Публичный ключ для клиентов.
gpg --batch --export "$GPG_KEY_ID" > "$APT/$GPG_KEY_ID.gpg" 2>/dev/null
[ -s "$APT/$GPG_KEY_ID.gpg" ] || { echo "нет публичного ключа $GPG_KEY_ID" >&2; exit 1; }

gpg --verify "$DISTS/Release.gpg" "$DISTS/Release" >/dev/null 2>&1 \
  || { echo "подпись Release.gpg не сходится" >&2; exit 1; }
echo "apt-index: готово $SUITE ($ARCHES) -> $APT"
