#!/bin/sh
# Tests for deploy/ci-gate.sh against a mock Gitea status API (python3).
# Run: sh deploy/test-ci-gate.sh   (needs git, curl, python3; no Docker, no network)
set -eu

here=$(cd "$(dirname "$0")" && pwd)
gate="$here/ci-gate.sh"
tmp=$(mktemp -d)
srv_pid=""
cleanup() { [ -z "$srv_pid" ] || kill "$srv_pid" 2>/dev/null || true; rm -rf "$tmp"; }
trap cleanup EXIT INT TERM

SRV=1111111111111111111111111111111111111111
WEB=2222222222222222222222222222222222222222

# Fake umbrella: a commit whose tree pins two gitlinks.
git init -q "$tmp/umbrella"
(
  cd "$tmp/umbrella"
  git update-index --add --cacheinfo "160000,$SRV,server"
  git update-index --add --cacheinfo "160000,$WEB,web-client"
  git -c user.name=t -c user.email=t@t commit -q -m pins
)

# Mock: per-SHA responses come from files in $tmp/api/<sha>; a file holding
# a bare HTTP code (e.g. "500") makes the server answer with that code.
# A "<sha>.seq" file holds one response per line, consumed in order (pending -> success).
mkdir "$tmp/api"
cat > "$tmp/mock.py" <<'EOF'
import http.server, os, sys
root = sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        if self.headers.get("Authorization") != "token t0k":
            self.send_response(401); self.end_headers(); return
        parts = self.path.split("/")  # /api/v1/repos/lumi/<repo>/commits/<sha>/status
        sha = parts[7] if len(parts) > 8 else ""
        seq = os.path.join(root, sha + ".seq")
        body = None
        if os.path.exists(seq):
            lines = open(seq).read().splitlines()
            body, rest = lines[0], lines[1:]
            if rest: open(seq, "w").write("\n".join(rest) + "\n")
            else: os.remove(seq)
        elif os.path.exists(os.path.join(root, sha)):
            body = open(os.path.join(root, sha)).read().strip()
        if body is None:
            self.send_response(404); self.end_headers(); return
        if body.isdigit():
            self.send_response(int(body)); self.end_headers(); return
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(body.encode())
s = http.server.HTTPServer(("127.0.0.1", 0), H)
open(os.path.join(root, "port"), "w").write(str(s.server_port))
s.serve_forever()
EOF
python3 "$tmp/mock.py" "$tmp/api" &
srv_pid=$!
for _ in $(seq 1 100); do [ -s "$tmp/api/port" ] && break; sleep 0.1; done
[ -s "$tmp/api/port" ] || { echo "mock server did not start"; exit 1; }
port=$(cat "$tmp/api/port")

status_json() { # <state> <ctx-state>
  printf '{"state":"%s","sha":"x","total_count":1,"statuses":[{"id":1,"status":"%s","target_url":"http://g/a/1","description":"","url":"http://g/s","context":"ci / test (push)","creator":{"id":1,"login":"bot"},"created_at":"2026-11-26T00:00:00Z"}],"repository":{"id":2,"name":"r"},"commit_url":"http://g/c","url":"http://g/u"}\n' "$1" "$2"
}
EMPTY='{"state":"","sha":"x","total_count":0,"statuses":[],"repository":null}'

pass=0
fail=0
# expect <name> <exit-code> <grep-pattern-or-empty> [env...]
expect() {
  name=$1 want=$2 pat=$3
  shift 3
  out=$(cd "$tmp/umbrella" && env GITEA_URL="http://127.0.0.1:$port" CI_STATUS_TOKEN=t0k \
    GATE_POLL_SECONDS=1 GATE_WAIT_SECONDS=2 GATE_FALLBACK_CMD="$tmp/fallback.sh" "$@" \
    sh "$gate" server=lumi-server web-client=lumi-web 2>&1) && got=0 || got=$?
  if [ "$got" = "$want" ] && { [ -z "$pat" ] || printf '%s' "$out" | grep -q -- "$pat"; }; then
    pass=$((pass + 1)); echo "ok   $name"
  else
    fail=$((fail + 1)); echo "FAIL $name (exit $got, want $want; pattern: $pat)"; printf '%s\n' "$out" | sed 's/^/     /'
  fi
}
set_api() { status_json "$2" "$2" > "$tmp/api/$1"; }
fallback() { printf '#!/bin/sh\necho "fallback-ran $1 $2"\nexit %s\n' "$1" > "$tmp/fallback.sh"; chmod +x "$tmp/fallback.sh"; }
fallback 0

set_api $SRV success; set_api $WEB success
expect "both green deploys" 0 "todos os submódulos com CI verde"

set_api $SRV failure
expect "red server is refused" 1 "::error::CI de server (lumi/lumi-server) NÃO está verde no SHA fixado $SRV: estado 'failure' (ci / test (push): failure)"
expect "red server does not run the fallback" 1 "deploy recusado; submódulos sem CI verde: server"

set_api $SRV success; set_api $WEB error
expect "error state on web is refused" 1 "submódulos sem CI verde: web-client"

set_api $WEB warning
expect "warning is not green" 1 "estado 'warning'"

set_api $WEB success
printf '%s\n%s\n' "$(status_json pending pending)" "$(status_json success success)" > "$tmp/api/$SRV.seq"
expect "pending then success waits and deploys" 0 "CI pendente"

set_api $SRV pending
expect "pending past the wait is refused" 1 "ainda pendente"
# The wait is one deadline for the whole gate: once it has passed, a second
# pending submodule is refused at once instead of getting its own full wait.
set_api $WEB pending
expect "pending wait is shared across submodules" 1 "submódulos sem CI verde: server web-client"
set_api $WEB success

set_api $SRV skipped
expect "skipped-only CI runs the fallback" 0 "fallback-ran server $SRV"

echo "$EMPTY" > "$tmp/api/$SRV"
expect "no statuses runs the fallback" 0 "fallback-ran server $SRV"
fallback 1
expect "failing fallback is refused" 1 "suíte de testes de server FALHOU"
expect "fallback off refuses" 1 "fallback desligado" GATE_FALLBACK=0

fallback 0
echo 500 > "$tmp/api/$SRV"
expect "API 500 falls back" 0 "HTTP 500"
set_api $SRV success
expect "missing token falls back for both" 0 "fallback-ran web-client $WEB" CI_STATUS_TOKEN=
expect "wrong token (401) falls back" 0 "HTTP 401" CI_STATUS_TOKEN=nope

# A ref without the gitlink is refused.
out=$(cd "$tmp/umbrella" && GITEA_URL=http://127.0.0.1:$port sh "$gate" tui-client=lumi-tui 2>&1) && got=0 || got=$?
if [ "$got" = 1 ] && printf '%s' "$out" | grep -q "não achei o ponteiro"; then
  pass=$((pass + 1)); echo "ok   missing gitlink is refused"
else
  fail=$((fail + 1)); echo "FAIL missing gitlink ($got): $out"
fi

echo "ci-gate tests: $pass passed, $fail failed"
[ "$fail" = 0 ]
