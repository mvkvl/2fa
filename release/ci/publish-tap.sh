#!/usr/bin/env bash
# release/ci/publish-tap.sh — выложить macOS-архивы, обновить Homebrew tap.
# GUI-архивы берутся из GitHub Release; CLI-архивы — из Gitea Packages.
# env: VERSION, REV (default 1), TAP_VER, WITH_GUI (1/0), TAG, GITHUB_REPO,
#      TAP_REPO_SLUG, TAP_GITHUB_TOKEN.
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
need_cmd rsync
need_cmd ssh
need_cmd git
need_cmd curl
need_cmd sha256sum

VERSION="${VERSION:-$(project_version)}"
validate_version "$VERSION"
REV="${REV:-1}"
TAP_VER="${TAP_VER:-$(tap_ver "$VERSION" "$REV")}"
WITH_GUI="${WITH_GUI:-1}"
[ -n "${TAP_GITHUB_TOKEN:-}" ] || { echo "нет TAP_GITHUB_TOKEN" >&2; exit 1; }

TAP_DIST="$REL_ROOT/tap/dist"
rm -rf "$TAP_DIST"
mkdir -p "$TAP_DIST"

base="${GITHUB_RELEASE_BASE:-https://github.com/${GITHUB_REPO}/releases/download/${TAG:-v$VERSION}}"
for arch in amd64 arm64; do
  "$PKGS" get "$PKG_DARWIN" "$VERSION-$REV" \
    "2fa-$TAP_VER-darwin-$arch.tar.gz" "$TAP_DIST/"
  "$PKGS" get "$PKG_DARWIN" "$VERSION-$REV" \
    "2fa-$TAP_VER-darwin-$arch.tar.gz.sha256" "$TAP_DIST/"

  if [ "$WITH_GUI" = "1" ] || [ "$WITH_GUI" = "true" ]; then
    out="2fa-gui-$TAP_VER-darwin-$arch.tar.gz"
    curl -fL --retry 3 --retry-delay 2 \
      -o "$TAP_DIST/$out" \
      "$base/2fa-gui_${VERSION}_darwin_${arch}.app.tar.gz"
    (cd "$TAP_DIST" && sha256sum "$out" > "$out.sha256")
  fi
done

rsync -a --no-t --no-perms --no-owner --no-group -e "ssh $SSH_ARGS" \
  "$TAP_DIST/" "$REPO_HOST:$TAP_DIR/"
ssh $SSH_ARGS "$REPO_HOST" 2fa-prune-tap

# Клонируем в отдельный рабочий каталог: TAP_REPO может указывать на
# настоящий локальный checkout, который нельзя удалять.
TAP_CLONE="${TAP_CLONE:-$REL_ROOT/.work/tap-repo}"
rm -rf "$TAP_CLONE"
mkdir -p "$(dirname "$TAP_CLONE")"
git clone --depth 1 \
  "https://x-access-token:${TAP_GITHUB_TOKEN}@github.com/${TAP_REPO_SLUG}.git" \
  "$TAP_CLONE"
export TAP_REPO="$TAP_CLONE"

"$REL_ROOT/tap/update-formula.sh" "$TAP_VER"
if [ "$WITH_GUI" = "1" ] || [ "$WITH_GUI" = "true" ]; then
  "$REL_ROOT/tap/update-gui-formula.sh" "$TAP_VER"
fi

cd "$TAP_REPO"
git add "Formula/$TAP_FORMULA_CLI.rb"
if [ "$WITH_GUI" = "1" ] || [ "$WITH_GUI" = "true" ]; then
  git add "Formula/$TAP_FORMULA_GUI.rb"
fi
if ! git diff --cached --quiet; then
  git -c user.name="2fa-ci" -c user.email="dev@2fa.invalid" \
    commit -m "2fa $TAP_VER"
  git push origin HEAD
fi
echo "tap: опубликовано $TAP_VER"
