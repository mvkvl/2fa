#!/usr/bin/env bash
# release/ci/publish-apt.sh — выложить .deb, переиндексировать и подписать apt.
# env: VERSION, REV (default 1), SUITE (default stable), WITH_GUI (1/0),
#      TAG, GITHUB_REPO; SSH_ARGS/GPG_KEY_ID/REPO_HOST из settings.env.
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need_cmd rsync
need_cmd ssh
need_cmd gpg
need_cmd curl

VERSION="${VERSION:-$(project_version)}"
validate_version "$VERSION"
REV="${REV:-1}"
SUITE="${SUITE:-$DIST}"
WITH_GUI="${WITH_GUI:-1}"
PKG_VERSION="$VERSION-$REV"
case " $SUITES " in *" $SUITE "*) ;; *) echo "SUITE=$SUITE не входит в SUITES='$SUITES'" >&2; exit 1 ;; esac

APT="$REL_ROOT/apt"
POOL="$APT/pool/$SUITE/$COMPONENT"
POOL_CLI="$POOL/2/2fa"
POOL_GUI="$POOL/2/2fa-gui"
mkdir -p "$POOL_CLI" "$POOL_GUI"

"$PKGS" get "$PKG_DEB" "$PKG_VERSION" "2fa_${PKG_VERSION}_amd64.deb" "$POOL_CLI/"
"$PKGS" get "$PKG_DEB" "$PKG_VERSION" "2fa_${PKG_VERSION}_arm64.deb" "$POOL_CLI/"

if [ "$WITH_GUI" = "1" ] || [ "$WITH_GUI" = "true" ]; then
  base="${GITHUB_RELEASE_BASE:-https://github.com/${GITHUB_REPO}/releases/download/${TAG:-v$VERSION}}"
  need_cmd curl
  curl -fL --retry 3 --retry-delay 2 \
    -o "$POOL_GUI/2fa-gui_${PKG_VERSION}_amd64.deb" \
    "$base/2fa-gui_${PKG_VERSION}_amd64.deb"
else
  echo "GUI: пропущено (WITH_GUI=$WITH_GUI)"
fi

gpg --batch --export "$GPG_KEY_ID" > "$APT/2fa-repo.gpg"
rsync -a --no-t --no-perms --no-owner --no-group -e "ssh $SSH_ARGS" \
  "$APT/2fa-repo.gpg" "$REPO_HOST:$APT_DIR/"
rsync -a --no-t --no-perms --no-owner --no-group -e "ssh $SSH_ARGS" \
  "$APT/pool/" "$REPO_HOST:$APT_DIR/pool/"

ssh $SSH_ARGS "$REPO_HOST" 2fa-apt-index

mkdir -p "$APT/dists"
rsync -a --delete -e "ssh $SSH_ARGS" \
  "$REPO_HOST:$APT_DIR/dists/" "$APT/dists/"

for dist in $SUITES; do
  rel="$APT/dists/$dist/Release"
  [ -f "$rel" ] || { echo "нет $rel после индексации" >&2; exit 1; }
  gpg --yes --batch -u "$GPG_KEY_ID" -abs -o "$APT/dists/$dist/Release.gpg" "$rel"
  gpg --yes --batch -u "$GPG_KEY_ID" --clearsign -o "$APT/dists/$dist/InRelease" "$rel"
done

rsync -a --no-t --no-perms --no-owner --no-group -e "ssh $SSH_ARGS" \
  "$APT/dists/" "$REPO_HOST:$APT_DIR/dists/"
echo "apt: опубликовано $VERSION-$REV в $SUITE"
