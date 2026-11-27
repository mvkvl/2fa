#!/usr/bin/env bash
# release/tap/update-gui-formula.sh <tap-version> — сгенерировать
# Formula/twofa-gui.rb. Это formula, а не cask: ad-hoc подпись без
# Developer ID не проходит Gatekeeper после quarantine, а formula
# устанавливает .app без карантина.
set -euo pipefail
# shellcheck source=../ci/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../ci/common.sh"

TAP_VER="${1:?usage: $0 <tap-version>}"
[ -n "${TAP_REPO:-}" ] || { echo "TAP_REPO не задан" >&2; exit 1; }
DIST="$REL_ROOT/tap/dist"

sha_for() {
  local arch="$1"
  local f="$DIST/2fa-gui-$TAP_VER-darwin-$arch.tar.gz.sha256"
  [ -f "$f" ] || { echo "нет $f" >&2; exit 1; }
  awk '{print $1}' "$f"
}

SHA_ARM64="$(sha_for arm64)"
SHA_AMD64="$(sha_for amd64)"
mkdir -p "$TAP_REPO/Formula"

cat > "$TAP_REPO/Formula/$TAP_FORMULA_GUI.rb" <<EOF
class TwofaGui < Formula
  desc "TOTP two-factor authentication GUI"
  homepage "https://github.com/mvkvl/2fa"
  version "$TAP_VER"
  license "MIT"

  depends_on macos: ">= :monterey"

  on_macos do
    on_arm do
      url "$TAP_BASE_URL/2fa-gui-$TAP_VER-darwin-arm64.tar.gz"
      sha256 "$SHA_ARM64"
    end

    on_intel do
      url "$TAP_BASE_URL/2fa-gui-$TAP_VER-darwin-amd64.tar.gz"
      sha256 "$SHA_AMD64"
    end
  end

  def install
    libexec.install "2fa.app"
    (bin/"2fa-gui").write <<~SH
      #!/bin/sh
      exec open "#{opt_libexec}/2fa.app" "\$@"
    SH
    chmod 0755, bin/"2fa-gui"
  end

  def caveats
    <<~EOS
      Приложение подписано ad-hoc (без Developer ID). При первом запуске
      macOS может попросить подтверждение в System Settings → Privacy & Security.
    EOS
  end

  test do
    assert_predicate libexec/"2fa.app", :directory?
  end
end
EOF
echo "formula: $TAP_REPO/Formula/$TAP_FORMULA_GUI.rb"
