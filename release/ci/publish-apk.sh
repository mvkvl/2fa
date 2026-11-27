#!/usr/bin/env bash
# release/ci/publish-apk.sh — выложить .apk, переиндексировать и подписать APKINDEX.
# env: VERSION, REV (default 1), SUITE (default stable).
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need_cmd rsync
need_cmd ssh
need_cmd openssl
need_cmd abuild-sign

VERSION="${VERSION:-$(project_version)}"
validate_version "$VERSION"
REV="${REV:-1}"
SUITE="${SUITE:-$DIST}"
case " $APK_SUITES " in *" $SUITE "*) ;; *) echo "SUITE=$SUITE не входит в APK_SUITES='$APK_SUITES'" >&2; exit 1 ;; esac

KEY="$HOME/.abuild/$APK_KEY_NAME"
[ -f "$KEY" ] || { echo "нет ключа abuild: $KEY" >&2; exit 1; }
[ -f "$KEY.pub" ] || openssl rsa -in "$KEY" -pubout > "$KEY.pub" 2>/dev/null

STAGE="$REL_ROOT/apk/stage"
rm -rf "$STAGE"
for arch in $APK_ARCHES; do
  mkdir -p "$STAGE/$arch"
  "$PKGS" get "$PKG_APK" "$VERSION-$REV" \
    "2fa-$VERSION-r$REV-$arch.apk" \
    "$STAGE/$arch/2fa-$VERSION-r$REV.apk"
done

cp "$KEY.pub" "$REL_ROOT/apk/$APK_KEY_NAME.pub"
rsync -a --no-t --no-perms --no-owner --no-group -e "ssh $SSH_ARGS" \
  "$REL_ROOT/apk/$APK_KEY_NAME.pub" "$REPO_HOST:$APK_DIR/"
rsync -a --no-t --no-perms --no-owner --no-group -e "ssh $SSH_ARGS" \
  "$STAGE/" "$REPO_HOST:$APK_DIR/$SUITE/"

ssh $SSH_ARGS "$REPO_HOST" 2fa-apk-index

TMP="$REL_ROOT/apk/tmp"
rm -rf "$TMP"
for arch in $APK_ARCHES; do
  mkdir -p "$TMP/$arch"
  rsync -a -e "ssh $SSH_ARGS" \
    "$REPO_HOST:$APK_DIR/$SUITE/$arch/APKINDEX.tar.gz" "$TMP/$arch/APKINDEX.tar.gz"
  PACKAGER_PRIVKEY="$KEY" abuild-sign "$TMP/$arch/APKINDEX.tar.gz"
  rsync -a --no-t --no-perms --no-owner --no-group -e "ssh $SSH_ARGS" \
    "$TMP/$arch/APKINDEX.tar.gz" "$REPO_HOST:$APK_DIR/$SUITE/$arch/APKINDEX.tar.gz"
done
echo "apk: опубликовано $VERSION-r$REV в $SUITE"
