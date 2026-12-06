#!/usr/bin/env bash
# builder/build.sh — собрать и запушить builder-образы 2fa.
#
#   builder/build.sh          — все образы
#   builder/build.sh linux    — только deb/gui-образ
#   builder/build.sh apk      — только apk-образ
#   builder/build.sh help     — эта справка
#
# Образы:
#   linux — debian trixie + Go + GTK4/WebKitGTK 6.0: CLI, GUI, deb.
#   apk   — alpine + Go + abuild: сборка .apk (x86_64/aarch64).
#
# Сборщик: podman (по умолчанию) или docker — BUILDER_ENGINE=podman|docker.
# Регистри по умолчанию — HTTP (cr.slink.ws), поэтому push идёт с
# --tls-verify=false; сначала выполните `podman login --tls-verify=false <registry>`
# (или BUILDER_PUSH=0, чтобы только собрать локально).
#
# Переменные:
#   BUILDER_TAG=1              тег образа
#   BUILDER_PLATFORM=linux/amd64  целевая платформа
#   BUILDER_ENGINE=auto        podman | docker | auto
#   BUILDER_PUSH=1             0 — не пушить
#   BUILDER_INSECURE=1         0 — проверять TLS при push (для HTTPS-регистри)
#   BUILDER_ADD_HOST=host:ip   дополнительный --add-host (можно несколько через запятую)
set -euo pipefail

REGISTRY="${BUILDER_REGISTRY:-cr.slink.ws/slink}"
REGISTRY_HOST="${REGISTRY%%/*}"
TAG="${BUILDER_TAG:-1}"
PLATFORM="${BUILDER_PLATFORM:-linux/amd64}"
PUSH="${BUILDER_PUSH:-1}"
INSECURE="${BUILDER_INSECURE:-1}"
ADD_HOST="${BUILDER_ADD_HOST:-}"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGES=(linux apk)
CONTEXTS=(linux apk)
NAMES=(2fa-builder-linux 2fa-builder-apk)

usage() {
  sed -n '2,/^set -euo/p' "$0" | sed -n 's/^#   //p;s/^# //p' | sed '/^$/d'
  exit 0
}

pick_engine() {
  case "${BUILDER_ENGINE:-auto}" in
    podman | docker) printf '%s' "$BUILDER_ENGINE" ;;
    auto)
      if command -v podman >/dev/null 2>&1; then
        printf 'podman'
      elif command -v docker >/dev/null 2>&1; then
        printf 'docker'
      else
        echo "нет ни podman, ни docker" >&2
        exit 1
      fi
      ;;
    *)
      echo "BUILDER_ENGINE: ожидается podman|docker|auto, получено '$BUILDER_ENGINE'" >&2
      exit 1
      ;;
  esac
}

want="${1:-all}"
[ "$want" = "help" ] && usage

ENGINE="$(pick_engine)"
case "$ENGINE" in
  podman) BUILD=(podman build --platform "$PLATFORM") ;;
  docker) BUILD=(docker build --platform "$PLATFORM") ;;
esac

BUILD_ARGS=()
if [ -n "$ADD_HOST" ]; then
  IFS=',' read -r -a hosts <<<"$ADD_HOST"
  for h in "${hosts[@]}"; do
    if [ -n "$h" ]; then
      BUILD_ARGS+=(--add-host "$h")
    fi
  done
fi

for i in "${!IMAGES[@]}"; do
  name="${IMAGES[$i]}"
  ctx="${CONTEXTS[$i]}"
  if [ "$want" != "all" ] && [ "$want" != "$name" ]; then
    continue
  fi
  ref="$REGISTRY/${NAMES[$i]}:$TAG"
  echo "=== $name → $ref ($ENGINE, $PLATFORM) ==="
  "${BUILD[@]}" ${BUILD_ARGS[@]+"${BUILD_ARGS[@]}"} -t "$ref" "$HERE/$ctx"

  if [ "$PUSH" != "1" ]; then
    echo "BUILDER_PUSH=0 — образ собран локально, push пропущен"
    continue
  fi

  case "$ENGINE" in
    podman)
      login="$(podman login --get-login "$REGISTRY_HOST" 2>/dev/null || true)"
      if [ -z "$login" ]; then
        echo "нет логина в $REGISTRY_HOST: podman login --tls-verify=false $REGISTRY_HOST" >&2
        exit 1
      fi
      if [ "$INSECURE" = "1" ]; then
        podman push --tls-verify=false "$ref"
      else
        podman push "$ref"
      fi
      ;;
    docker)
      docker push "$ref"
      ;;
  esac
done
