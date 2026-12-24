#!/usr/bin/env bash
# Oracle for FR-108 (S-006, T-006): only the store daemon reads the tracker key. A local fake upstream stands in for the
# tracker, and a daemon runs on a temporary home with port 0; its config points the project at the fake. The key file
# holds a sentinel that only this test knows. Checks: a call with the configured base is served, and the fake sees the
# sentinel as x-api-key, though the caller names another key file; a call with another base is refused before any upstream
# request, so the fake logs nothing new; the sentinel is in no response body and no daemon output. Nothing contacts a real tracker.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
daemon="$here/skills/store-contract/scripts/store-daemon.ts"
tmp="$(tmpdir)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT
fails=0
expect() { if "${@:2}"; then echo "ok:   $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }
json_is() { python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); sys.exit(0 if eval(sys.argv[2]) else 1)' "$1" "$2" 2>/dev/null; }

# The fake upstream: logs each request's path and x-api-key, and answers a documents list with an empty list.
cat > "$tmp/fake-upstream.ts" <<'TS'
import fs from "node:fs";
const log = process.argv[2];
const server = Bun.serve({
  hostname: "127.0.0.1",
  port: 0,
  fetch(req) {
    const path = new URL(req.url).pathname;
    fs.appendFileSync(log, `${JSON.stringify({ method: req.method, path, key: req.headers.get("x-api-key") })}\n`);
    if (req.method === "GET" && /^\/api\/projects\/[^/]+\/documents$/.test(path)) return Response.json([]);
    return Response.json({ message: "not found" }, { status: 404 });
  },
});
console.log(`fake upstream listening on ${server.port}`);
TS
upstream_log="$tmp/upstream.log"; : > "$upstream_log"
bun "$tmp/fake-upstream.ts" "$upstream_log" >"$tmp/upstream.out" 2>&1 &
for _ in $(seq 100); do grep -q "listening on" "$tmp/upstream.out" 2>/dev/null && break; sleep 0.1; done
fport="$(sed -n 's/.*listening on \([0-9]*\).*/\1/p' "$tmp/upstream.out")"
[ -n "$fport" ] || { echo "FAIL: the fake upstream did not start"; exit 1; }

# The sentinel key: written to the key file only. The daemon reads it; no caller and no output may show it.
sentinel="SENTINEL-KEY-$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
printf '%s\n' "$sentinel" > "$tmp/key"
chmod 600 "$tmp/key"

# The daemon: a temporary home, port 0, and a config that gives the project its base and key file.
home="$tmp/home"; mkdir -p "$home"
printf '{"port": 0, "projects": {"APIPE": {"base": "http://127.0.0.1:%s", "keyFile": "%s"}}}\n' "$fport" "$tmp/key" > "$home/config.json"
CKSTACK_DAEMON_HOME="$home" bun "$daemon" >"$tmp/daemon.log" 2>&1 &
for _ in $(seq 200); do grep -q "listening on" "$tmp/daemon.log" 2>/dev/null && break; sleep 0.1; done
dport="$(sed -n 's/.*listening on [0-9.]*:\([0-9]*\).*/\1/p' "$tmp/daemon.log")"
[ -n "$dport" ] || { echo "FAIL: the daemon did not start"; cat "$tmp/daemon.log"; exit 1; }

# call <id> <base>: lists APIPE's documents through the daemon, naming the base and a key file that does not exist.
call() {
  local body
  body="$(printf '{"jsonrpc":"2.0","id":%s,"method":"tools/call","params":{"name":"store_list_documents","arguments":{"store":{"kind":"itsaplan","project":"APIPE","base":"%s","keyFile":"%s"}}}}' "$1" "$2" "$tmp/no-such-key")"
  curl -s --max-time 30 -o "$tmp/r$1.json" -H "Authorization: Bearer $(cat "$home/token")" -H "Content-Type: application/json" -X POST --data-binary "$body" "http://127.0.0.1:$dport/mcp"
}
saw_key() { python3 -I -c 'import json, sys; rows = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]; sys.exit(0 if any(r["key"] == sys.argv[2] for r in rows) else 1)' "$upstream_log" "$sentinel" 2>/dev/null; }
no_key() { ! grep -qF -- "$sentinel" "$tmp/r1.json" "$tmp/r2.json" "$tmp/daemon.log"; }

call 1 "http://127.0.0.1:$fport"
expect "a call with the configured base is served: a result, not an error" json_is "$tmp/r1.json" "'result' in d and not d['result'].get('isError')"
expect "the fake upstream sees the sentinel as x-api-key, though the caller named another key file" saw_key

mid="$(wc -l < "$upstream_log")"
call 2 "http://localhost:$fport"
expect "a call with another base is refused: a JSON-RPC -32602 error that says so" json_is "$tmp/r2.json" "'result' not in d and d['error']['code'] == -32602 and 'refused' in d['error']['message']"
expect "...and the fake upstream receives no request for it" [ "$(wc -l < "$upstream_log")" = "$mid" ]

expect "the sentinel is in no response body and no daemon output" no_key

if [ "$fails" -eq 0 ]; then echo "all FR-108 checks passed"; exit 0; fi
echo "$fails check(s) failed"
exit 1
