#!/usr/bin/env bash
# release/ci/build-deb.sh — собрать .deb для CLI 2fa (amd64 + arm64).
# env: VERSION, REV (default 1), ARCHS (default "amd64 arm64"), OUT.
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need_cmd go
need_cmd dpkg-deb

VERSION="${VERSION:-$(project_version)}"
validate_version "$VERSION"
REV="${REV:-1}"
ARCHS="${ARCHS:-amd64 arm64}"
OUT="${OUT:-$REL_ROOT/dist}"
mkdir -p "$OUT"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

build_bin() {
  local arch="$1"
  (cd "$PROJECT_SRC" && \
    CGO_ENABLED=0 GOOS=linux GOARCH="$arch" \
      go build -trimpath -buildvcs=false \
        -ldflags "-s -w -buildid= -X main.version=$VERSION" \
        -o "$WORK/2fa-$arch" .)
}

# Man-страницу генерируем один раз — бинарником amd64.
build_bin amd64
"$WORK/2fa-amd64" docs --format man | gzip -9n > "$WORK/2fa.1.gz"

for arch in $ARCHS; do
  [ "$arch" = amd64 ] || build_bin "$arch"
  stage="$WORK/stage-$arch"
  install -d "$stage/DEBIAN" \
    "$stage/usr/bin" \
    "$stage/usr/share/man/man1" \
    "$stage/usr/share/doc/2fa"

  install -m 0755 "$WORK/2fa-$arch" "$stage/usr/bin/2fa"
  install -m 0644 "$WORK/2fa.1.gz" "$stage/usr/share/man/man1/2fa.1.gz"
  install -m 0644 "$PROJECT_SRC/LICENSE" "$stage/usr/share/doc/2fa/copyright"
  install -m 0644 "$PROJECT_SRC/README.md" "$stage/usr/share/doc/2fa/README.md"

  {
    echo "2fa ($VERSION-$REV) stable; urgency=medium"
    echo
    echo "  * Release $VERSION."
    echo
    echo " -- mvkvl <mvkvl@users.noreply.github.com>  $(date -R)"
  } > "$stage/usr/share/doc/2fa/changelog.Debian"
  gzip -9n "$stage/usr/share/doc/2fa/changelog.Debian"

  size="$(du -sk "$stage" | awk '{print $1}')"
  cat > "$stage/DEBIAN/control" <<EOF
Package: 2fa
Version: $VERSION-$REV
Architecture: $arch
Maintainer: mvkvl <mvkvl@users.noreply.github.com>
Installed-Size: $size
Section: utils
Priority: optional
Homepage: https://github.com/mvkvl/2fa
Recommends: gnome-keyring | kwalletmanager
Description: TOTP two-factor authentication CLI
 2fa stores TOTP secrets locally, protects them with a passphrase or
 the system keyring, and prints one-time codes on demand.
EOF

  dpkg-deb --root-owner-group --build "$stage" \
    "$OUT/2fa_${VERSION}-${REV}_${arch}.deb"
  echo "built: $OUT/2fa_${VERSION}-${REV}_${arch}.deb"
done
