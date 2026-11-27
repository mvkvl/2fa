#!/usr/bin/env bash
# release/ci/pkgs.sh — Gitea Packages (Generic) как хранилище артефактов
# между build- и publish-джобами.
#
# Пакет: owner=$PKG_OWNER (по умолчанию mvkvl), name=<PKG_DEB|PKG_DARWIN|PKG_APK>,
# version=<VERSION>-<REV> (для stable REV=1).
#
#   list <name>                    — версии пакета
#   maxrev <name> <VER>            — максимальная числовая ревизия версии VER
#   files <name> <ver>             — файлы версии
#   put <name> <ver> <file> <src>  — загрузить файл
#   replace <name> <ver> <src>...  — перезалить файлы по имени (Gitea не умеет
#                                    перезаписывать отдельный файл)
#   get <name> <ver> <file> <dst>  — скачать файл
#   del <name> <ver>               — удалить версию (404 — ок)
#   prune <name> <VER>             — удалить версии с префиксом VER-
#   wipe <name>                    — удалить все версии
#
# env: GITEA_URL, PACKAGES_TOKEN (write:package), PKG_OWNER.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../settings.env
source "$HERE/../settings.env"

GITEA_URL="${GITEA_URL:-http://git.slink.ws}"
TOKEN="${PACKAGES_TOKEN:-}"
PKG_OWNER="${PKG_OWNER:-mvkvl}"

[ -n "$TOKEN" ] || { echo "PACKAGES_TOKEN не задан" >&2; exit 1; }
command -v curl >/dev/null || { echo "curl не найден" >&2; exit 1; }

API="$GITEA_URL/api/v1"
API_PKG="$GITEA_URL/api/packages"
AUTH=(-u "x-access-token:$TOKEN")

cmd="${1:-}"; [ -n "$cmd" ] || { echo "usage: pkgs.sh <list|maxrev|files|put|replace|get|del|prune|wipe> <name> [...]" >&2; exit 1; }
name="${2:-}"; [ -n "$name" ] || { echo "нужно имя пакета" >&2; exit 1; }
shift 2

list() {
  curl -fsS -m 30 "${AUTH[@]}" "$API/packages/$PKG_OWNER/generic/$name" 2>/dev/null \
    | grep -o '"version":"[^"]*"' | sed 's/.*:"//; s/"$//' \
    || true
}

maxrev() {
  local ver="$1" max=0 n
  while read -r v; do
    case "$v" in
      "$ver-"*) n="${v#"$ver"-}"; [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -gt "$max" ] && max="$n" ;;
    esac
  done < <(list)
  echo "$max"
}

files() {
  local ver="$1"
  curl -fsS -m 30 "${AUTH[@]}" "$API_PKG/$PKG_OWNER/generic/$name/$ver/files" 2>/dev/null \
    | grep -o '"name":"[^"]*"' | sed 's/.*:"//; s/"$//' \
    || true
}

put() {
  local ver="$1" file="$2" src="$3" code
  [ -f "$src" ] || { echo "нет файла: $src" >&2; exit 1; }
  code="$(curl -sS -m 120 -o /dev/null -w '%{http_code}' -X PUT "${AUTH[@]}" \
    -H "Content-Type: application/octet-stream" \
    --data-binary "@$src" \
    "$API_PKG/$PKG_OWNER/generic/$name/$ver/$file" || true)"
  case "$code" in
    200|201|204) echo "PUT OK: $name/$ver/$file" ;;
    409)
      echo "PUT failed: $name/$ver/$file — файл уже есть в версии" >&2
      echo "используй replace (он перезаливает версию, сохраняя остальные файлы)" >&2
      exit 1 ;;
    *) echo "PUT failed: $name $ver $file http=$code" >&2; exit 1 ;;
  esac
}

replace() {
  local ver="$1"; shift
  [ $# -ge 1 ] || { echo "replace: нечего загружать" >&2; exit 1; }
  local tmp f src skip
  tmp="$(mktemp -d)"
  while read -r f; do
    [ -z "$f" ] && continue
    skip=0
    for src in "$@"; do
      if [ "$f" = "$(basename "$src")" ]; then skip=1; break; fi
    done
    [ "$skip" = 1 ] && continue
    get "$ver" "$f" "$tmp/$f"
  done < <(files "$ver")
  del "$ver"
  for f in "$tmp"/*; do
    [ -f "$f" ] && put "$ver" "$(basename "$f")" "$f"
  done
  for src in "$@"; do
    put "$ver" "$(basename "$src")" "$src"
  done
  rm -rf "$tmp"
}

get() {
  local ver="$1" file="$2" dst="$3"
  case "$dst" in
    */) mkdir -p "$dst"; dst="$dst$file" ;;
    *) mkdir -p "$(dirname "$dst")" ;;
  esac
  curl -fsS -m 120 "${AUTH[@]}" \
    -o "$dst" \
    "$API_PKG/$PKG_OWNER/generic/$name/$ver/$file" \
    || { echo "GET failed: $name/$ver/$file" >&2; exit 1; }
  echo "GET OK: $name/$ver/$file -> $dst"
}

del() {
  local ver="$1" code
  code="$(curl -sS -m 30 -o /dev/null -w '%{http_code}' -X DELETE "${AUTH[@]}" \
    "$API_PKG/$PKG_OWNER/generic/$name/$ver" || true)"
  case "$code" in
    204) echo "DEL OK: $name $ver" ;;
    404) echo "DEL skip: $name $ver (нет версии)" ;;
    *) echo "DEL failed: $name $ver http=$code" >&2; exit 1 ;;
  esac
}

prune() {
  local ver="$1" v
  while read -r v; do
    [ -z "$v" ] && continue
    case "$v" in
      "$ver-"*) del "$v" ;;
    esac
  done < <(list)
  echo "PRUNED: $name (keep $ver-*)"
}

wipe() {
  local v
  while read -r v; do
    [ -z "$v" ] && continue
    del "$v"
  done < <(list)
  echo "WIPED: $name"
}

case "$cmd" in
  list) list ;;
  maxrev) maxrev "$1" ;;
  files) files "$1" ;;
  put) put "$1" "$2" "$3" ;;
  replace) replace "$@" ;;
  get) get "$1" "$2" "$3" ;;
  del) del "$1" ;;
  prune) prune "$1" ;;
  wipe) wipe ;;
  *) echo "unknown command: $cmd" >&2; exit 1 ;;
esac
