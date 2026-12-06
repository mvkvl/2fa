#!/usr/bin/env bash
# release/gitea-dispatch.sh v0.1.0 — синхронизировать GitHub-зеркало в Gitea
# и запустить workflow publish с нужным тегом.
#
# Требуется GITEA_TOKEN с правами write:repository (mirror-sync + actions).
# Gitea-hosted runners не могут достучаться до приватного git.slink.ws,
# поэтому запуск ручной; GitHub workflow сюда не ходит.
set -euo pipefail
GITEA_URL="${GITEA_URL:-http://git.slink.ws}"
REPO="${GITEA_REPO:-mvkvl/2fa}"
TAG="${1:-}"
TOKEN="${GITEA_TOKEN:-}"
[ -n "$TAG" ] || { echo "usage: GITEA_TOKEN=... $0 v0.1.0" >&2; exit 1; }
[ -n "$TOKEN" ] || { echo "GITEA_TOKEN не задан" >&2; exit 1; }
command -v curl >/dev/null || { echo "нужен curl" >&2; exit 1; }

api="$GITEA_URL/api/v1/repos/$REPO"

echo "mirror-sync: $REPO"
curl -fsS -X POST -H "Authorization: token $TOKEN" "$api/mirror-sync" >/dev/null \
  || echo "mirror-sync недоступен (репозиторий не зеркало?) — продолжаю"

echo "жду тег $TAG в Gitea..."
for _ in $(seq 1 30); do
  if curl -fsS -H "Authorization: token $TOKEN" "$api/git/refs/tags/$TAG" >/dev/null 2>&1; then
    echo "тег найден"
    break
  fi
  sleep 2
done

echo "dispatch: release.yml @ master, tag=$TAG"
curl -fsS -X POST -H "Authorization: token $TOKEN" \
  -H 'Content-Type: application/json' \
  -d "{\"ref\":\"master\",\"inputs\":{\"channel\":\"stable\",\"ref\":\"$TAG\",\"rev\":\"\",\"publish\":\"true\"}}" \
  "$api/actions/workflows/release.yml/dispatches" >/dev/null
echo "запущено: $GITEA_URL/$REPO/actions"
