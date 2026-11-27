#!/usr/bin/env bash
# release/linux/make-deb.sh — упаковать готовый GUI-бинарник в .deb.
# env: BINARY, VERSION, DEB_VERSION, ARCH, OUT, ICON.
set -euo pipefail
BINARY="${BINARY:?BINARY не задан}"
VERSION="${VERSION:?VERSION не задан}"
DEB_VERSION="${DEB_VERSION:-$VERSION-1}"
ARCH="${ARCH:-amd64}"
OUT="${OUT:-$PWD/dist}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_SRC="$(cd "$HERE/../.." && pwd)"
ICON="${ICON:-$PROJECT_SRC/gui/assets/appicon.png}"
[ -f "$BINARY" ] || { echo "нет бинарника: $BINARY" >&2; exit 1; }
[ -f "$ICON" ] || { echo "нет иконки: $ICON" >&2; exit 1; }
command -v dpkg-deb >/dev/null || { echo "нужен dpkg-deb" >&2; exit 1; }
mkdir -p "$OUT"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
stage="$WORK/stage"
mkdir -p "$stage/DEBIAN" \
  "$stage/usr/bin" \
  "$stage/usr/share/applications" \
  "$stage/usr/share/icons/hicolor/1024x1024/apps" \
  "$stage/usr/share/pixmaps" \
  "$stage/usr/share/doc/2fa-gui"

install -m 0755 "$BINARY" "$stage/usr/bin/2fa-gui"
install -m 0644 "$HERE/2fa-gui.desktop" "$stage/usr/share/applications/2fa-gui.desktop"
install -m 0644 "$ICON" "$stage/usr/share/icons/hicolor/1024x1024/apps/2fa.png"
install -m 0644 "$ICON" "$stage/usr/share/pixmaps/2fa.png"
install -m 0644 "$PROJECT_SRC/LICENSE" "$stage/usr/share/doc/2fa-gui/copyright"
install -m 0644 "$PROJECT_SRC/README.md" "$stage/usr/share/doc/2fa-gui/README.md"

size="$(du -sk "$stage" | awk '{print $1}')"
cat > "$stage/DEBIAN/control" <<EOF
Package: 2fa-gui
Version: $DEB_VERSION
Architecture: $ARCH
Maintainer: mvkvl <mvkvl@users.noreply.github.com>
Installed-Size: $size
Section: utils
Priority: optional
Homepage: https://github.com/mvkvl/2fa
Depends: libgtk-4-1, libwebkitgtk-6.0-4
Recommends: gnome-keyring | kwalletmanager
Description: TOTP two-factor authentication GUI
 Desktop-приложение 2fa для управления TOTP-аккаунтами.
EOF

dpkg-deb --root-owner-group --build "$stage" \
  "$OUT/2fa-gui_${DEB_VERSION}_${ARCH}.deb"
echo "built: $OUT/2fa-gui_${DEB_VERSION}_${ARCH}.deb"
