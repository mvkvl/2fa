# release/ci/common.sh — общие функции релизных скриптов 2fa.
# Подключается из скриптов: source "$(dirname "$0")/common.sh".
set -euo pipefail

CI_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REL_ROOT="$(cd "$CI_DIR/.." && pwd)"

# shellcheck source=../settings.env
source "$REL_ROOT/settings.env"

PKGS="$CI_DIR/pkgs.sh"

project_version() {
  local v=""
  if [ -n "${VERSION:-}" ]; then
    v="$VERSION"
  elif [ -f "$PROJECT_SRC/VERSION" ]; then
    v="$(tr -d ' \n' < "$PROJECT_SRC/VERSION")"
  elif command -v git >/dev/null 2>&1 && git -C "$PROJECT_SRC" rev-parse --git-dir >/dev/null 2>&1; then
    v="$(git -C "$PROJECT_SRC" describe --tags --always --dirty 2>/dev/null || true)"
    v="${v#v}"
  fi
  [ -n "$v" ] || { echo "не удалось определить VERSION" >&2; exit 1; }
  printf '%s' "$v"
}

validate_version() {
  local v="$1"
  [[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)?$ ]] || {
    echo "некорректная версия: '$v' (ожидается X.Y.Z)" >&2
    exit 1
  }
}

# tap_ver <version> <revision>: rev=1 -> 0.1.0, rev>1 -> 0.1.0.2.
tap_ver() {
  if [ "${2:-1}" -gt 1 ]; then
    printf '%s.%s' "$1" "$2"
  else
    printf '%s' "$1"
  fi
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || { echo "не найдена команда: $1" >&2; exit 1; }
}
