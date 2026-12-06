#!/usr/bin/env bash
# release/ci/prune_test.sh — проверки отбора prune.sh (единица ретенции — ревизия)
# и DRY_RUN-поведения s3.sh (list реальный, delete/publish не уходят).
#
# Запуск: release/ci/prune_test.sh
# Требуется: bash, awk, sed, grep, curl, python3.
set -euo pipefail

# shellcheck source=prune.sh
source "$(dirname "${BASH_SOURCE[0]}")/prune.sh"

# Строки фикстуры: pkg<TAB>ver<TAB>rev<TAB>key, по 2 арха на ревизию.
gen_rev_rows() { # <ver> <rev>...
  local ver="$1" r a
  shift
  for r in "$@"; do
    for a in amd64 arm64; do
      printf '2fa\t%s\t%s\t2fa_%s-%s_%s.deb\n' "$ver" "$r" "$ver" "$r" "$a"
    done
  done
}

keys_of() { awk -F '\t' '{print $4}'; }

check() { # <name> <expected-keys> <input-rows>
  local name="$1" expected got
  expected="$(printf '%s' "$2" | sed '/^$/d' | sort)"
  got="$(printf '%s' "$3" | keep_or_delete | sort)"
  if [ "$got" = "$expected" ]; then
    echo "ok: $name"
  else
    echo "FAIL: $name" >&2
    echo "  want: [$expected]" >&2
    echo "  got:  [$got]" >&2
    exit 1
  fi
}

unit_tests() {
  # (а) 3 ревизии × 2 арха, KEEP_CUR_REVS=3 → удалять нечего.
  KEEP_CUR_REVS=3 KEEP_PREV_VERS=2
  check "(а) 3 ревизии × 2 арха → пусто" \
    "" \
    "$(gen_rev_rows 0.1.0 1 2 3)"

  # (б) 5 ревизий × 2 арха, KEEP_CUR_REVS=3 → целиком ревизии 2 и 1 (4 ключа).
  KEEP_CUR_REVS=3 KEEP_PREV_VERS=2
  check "(б) 5 ревизий, cur=3 → ревизии 1,2 (4 ключа)" \
    "$(gen_rev_rows 0.1.0 1 2 | keys_of)" \
    "$(gen_rev_rows 0.1.0 1 2 3 4 5)"

  # (в) версии 0.2.0 (2 ревизии) и 0.1.0 (3 ревизии), prev=1:
  # у 0.2.0 обе ревизии (текущая версия), у 0.1.0 — только старшая ревизия.
  KEEP_CUR_REVS=3 KEEP_PREV_VERS=1
  check "(в) prev=1 → у 0.1.0 остаётся только ревизия 3" \
    "$(gen_rev_rows 0.1.0 1 2 | keys_of)" \
    "$(gen_rev_rows 0.1.0 1 2 3)$(gen_rev_rows 0.2.0 1 2)"
}

integration_dry_run() {
  local port rc out
  tmp="$(mktemp -d)"

  # Фикстура live: apt/stable, 5 ревизий × 2 арха.
  {
    local r a
    for r in 1 2 3 4 5; do
      for a in amd64 arm64; do
        printf 'live/2fa/apt/pool/stable/main/2/2fa/2fa_0.1.0-%s_%s.deb\n' "$r" "$a"
      done
    done
  } > "$tmp/keys"

  cat > "$tmp/server.py" <<'PY'
import json
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

keys_path, log_path, port_path = sys.argv[1:4]
with open(keys_path) as fh:
    all_keys = [line.strip() for line in fh if line.strip()]


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        n = int(self.headers.get("Content-Length", 0))
        raw = self.rfile.read(n)
        req = json.loads(raw or b"{}")
        with open(log_path, "a") as lf:
            lf.write(self.path + "\n")
        if self.path == "/v1/list":
            prefix = req.get("prefix", "")
            objects = [
                {"key": k, "size": 1, "etag": "e", "last_modified": "2026-12-06T10:00:00Z"}
                for k in all_keys
                if k.startswith(prefix)
            ]
            self._json(200, {"objects": objects})
        elif self.path == "/v1/delete":
            self._json(200, {"deleted": 0, "versions": 0})
        else:
            self._json(404, {"error": "unexpected"})

    def _json(self, code, payload):
        data = json.dumps(payload).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass


srv = HTTPServer(("127.0.0.1", 0), Handler)
with open(port_path, "w") as pf:
    pf.write(str(srv.server_address[1]))
srv.serve_forever()
PY

  : > "$tmp/log"
  python3 "$tmp/server.py" "$tmp/keys" "$tmp/log" "$tmp/port" &
  pid=$!
  trap 'if [ -n "${pid:-}" ]; then kill "$pid" 2>/dev/null || true; fi; if [ -n "${tmp:-}" ]; then rm -rf "$tmp"; fi' EXIT

  local i
  for i in $(seq 1 100); do
    [ -s "$tmp/port" ] && break
    sleep 0.05
  done
  port="$(cat "$tmp/port" 2>/dev/null || true)"
  [ -n "$port" ] || { echo "FAIL: тестовый сервер не поднялся" >&2; exit 1; }

  set +e
  out="$(DRY_RUN=1 REPO_PUB_URL="http://127.0.0.1:$port" REPO_PUB_TOKEN_PRUNE=test \
        KEEP_CUR_REVS=3 KEEP_PREV_VERS=2 SUITES=stable APK_SUITES=" " PROJECT=2fa \
        bash "$CI_DIR/prune.sh" 2>"$tmp/err")"
  rc=$?
  set -e
  [ "$rc" -eq 0 ] || { echo "FAIL: prune.sh rc=$rc" >&2; cat "$tmp/err" >&2; exit 1; }

  # DRY_RUN печатает запрос на удаление и ничего не удаляет.
  grep -q "DRY_RUN POST http://127.0.0.1:$port/v1/delete" "$tmp/err" \
    || { echo "FAIL: нет DRY_RUN POST /v1/delete" >&2; cat "$tmp/err" >&2; exit 1; }
  grep -q "2fa_0.1.0-1_amd64.deb" <<<"$out" \
    || { echo "FAIL: ревизия 1 не попала в список на удаление" >&2; echo "$out" >&2; exit 1; }
  grep -q "2fa_0.1.0-2_arm64.deb" <<<"$out" \
    || { echo "FAIL: ревизия 2 не попала в список на удаление" >&2; echo "$out" >&2; exit 1; }
  grep -q -- "2fa_0.1.0-5_amd64.deb" <<<"$out" \
    && { echo "FAIL: свежая ревизия 5 попала в список на удаление" >&2; exit 1; } || true

  # list — реальный запрос к серверу; delete в DRY_RUN не ушёл.
  grep -q "^/v1/list$" "$tmp/log" \
    || { echo "FAIL: list не дошёл до API (подменён dry-run)" >&2; cat "$tmp/log" >&2; exit 1; }
  if grep -q "^/v1/delete$" "$tmp/log"; then
    echo "FAIL: DRY_RUN delete ушёл в API" >&2
    exit 1
  fi
  echo "ok: DRY_RUN prune печатает POST /v1/delete, list реальный, delete не ушёл"
}

unit_tests
integration_dry_run
echo "prune_test: все проверки пройдены"
