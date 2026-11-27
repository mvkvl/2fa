#!/usr/bin/env bash
# release/macos/make-app.sh — собрать 2fa.app, подписать ad-hoc и упаковать.
# env: BINARY, VERSION, ARCH, OUT, ICON.
set -euo pipefail
BINARY="${BINARY:?BINARY не задан}"
VERSION="${VERSION:?VERSION не задан}"
ARCH="${ARCH:?ARCH не задан}"
OUT="${OUT:-$PWD/dist}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_SRC="$(cd "$HERE/../.." && pwd)"
ICON="${ICON:-$PROJECT_SRC/gui/assets/appicon.png}"
[ -f "$BINARY" ] || { echo "нет бинарника: $BINARY" >&2; exit 1; }
[ -f "$ICON" ] || { echo "нет иконки: $ICON" >&2; exit 1; }
for c in sips iconutil codesign ditto tar; do command -v "$c" >/dev/null || { echo "нужен $c" >&2; exit 1; }; done
mkdir -p "$OUT"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/2fa.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

install -m 0755 "$BINARY" "$APP/Contents/MacOS/2fa"
printf 'APPL????' > "$APP/Contents/PkgInfo"

ICONSET="$WORK/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z "$s" "$s" "$ICON" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z "$((s * 2))" "$((s * 2))" "$ICON" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/appicon.icns"

BUILD_VERSION="$(printf '%s' "$VERSION" | tr -cd '0-9.')"
[ -n "$BUILD_VERSION" ] || BUILD_VERSION=0.0.0
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>ru</string>
  <key>CFBundleExecutable</key><string>2fa</string>
  <key>CFBundleIconFile</key><string>appicon</string>
  <key>CFBundleIdentifier</key><string>com.mvkvl.2fa</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>2fa</string>
  <key>CFBundleDisplayName</key><string>2fa</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_VERSION</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
EOF

xattr -cr "$APP" 2>/dev/null || true
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"

name_zip="2fa-gui_${VERSION}_darwin_${ARCH}.zip"
name_tar="2fa-gui_${VERSION}_darwin_${ARCH}.app.tar.gz"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT/$name_zip"
tar -czf "$OUT/$name_tar" -C "$WORK" 2fa.app
echo "built: $OUT/$name_zip"
echo "built: $OUT/$name_tar"
