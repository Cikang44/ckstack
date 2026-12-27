#!/usr/bin/env bash
# Oracle for FR-151: the tracker key is read from the key file the caller names, is sent only to that tracker's origin, and
# its value appears in no argument, environment variable or output, also when the tracker rejects a call and echoes the key
# back. A sentinel stands in for the key, and a fake upstream for the tracker; nothing contacts a real one.
set -u
here="$(cd "$(dirname "$0")/.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
validate="$here/skills/evidence-study/scripts/validate-quotes.js"
review="$here/skills/evidence-study/scripts/check-review.js"
fetcher="$here/scripts/fetch-itsaplan-openapi.js"
server="$here/skills/store-contract/scripts/store-mcp.ts"
tmp="$(tmpdir)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT
fails=0
expect() { if "${@:2}"; then echo "ok:   $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }

# The sentinel: random, unmistakable, and not a real key. It is written to one temporary key file, and nowhere else.
sentinel="SENTINEL-KEY-$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
keyfile="$tmp/key"
printf '%s\n' "$sentinel" > "$keyfile"
chmod 600 "$keyfile"
# Positive control: the sentinel is found where it was written, so a clean run below means something.
grep -qF -- "$sentinel" "$keyfile" || { echo "FAIL: the control does not find the sentinel"; exit 1; }

# The fake upstream: logs each request (path, headers, body), answers reads as empty, and answers the MCP route with a result.
cat > "$tmp/fake-upstream.ts" <<'TS'
import fs from "node:fs";
const log = process.argv[2];
const server = Bun.serve({
  hostname: "127.0.0.1",
  port: 0,
  async fetch(req) {
    const url = new URL(req.url);
    const body = await req.text();
    fs.appendFileSync(log, `${JSON.stringify({ method: req.method, path: url.pathname, headers: Object.fromEntries(req.headers), body })}\n`);
    if (url.pathname.startsWith("/reject")) return new Response(`bad key ${req.headers.get("x-api-key")}`, { status: 401 });
    if (req.method === "POST" && url.pathname === "/api/mcp") {
      const rpc = JSON.parse(body);
      return Response.json({ jsonrpc: "2.0", id: rpc.id, result: { content: [{ type: "text", text: JSON.stringify({ id: 9001 }) }] } });
    }
    if (req.method === "GET") return Response.json({ items: [], nextCursor: null });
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

# The recorder, preloaded into each program: it writes the program's argument vector and environment to a file, which the checks read.
cat > "$tmp/record.ts" <<'TS'
import fs from "node:fs";
fs.writeFileSync(process.env.FR108_RECORD ?? "", JSON.stringify({ argv: process.argv, env: process.env }));
TS

# run <name> <program> <args...>: runs one program under the recorder. It sets last_rc (the exit code) and last_new (the
# requests the program caused at the fake upstream).
run() {
  local name="$1"; shift
  local before
  before="$(wc -l < "$upstream_log")"
  FR108_RECORD="$tmp/$name.record.json" timeout 60 bun --preload "$tmp/record.ts" "$@" >"$tmp/$name.out" 2>"$tmp/$name.err"
  last_rc=$?
  last_new=$(( $(wc -l < "$upstream_log") - before ))
}

run validate-quotes "$validate" --ledger 7 --store itsaplan --project APIPE --base "http://127.0.0.1:$fport" --key-file "$keyfile"
validate_new=$last_new
run check-review "$review" --root 7 --store itsaplan --project APIPE --base "http://127.0.0.1:$fport" --key-file "$keyfile"
review_new=$last_new
run fetch-itsaplan-openapi "$fetcher" --base "http://127.0.0.1:$fport" --key-file "$tmp/absent-key" --out "$tmp/openapi.json"
fetch_new=$last_new
fetch_rc=$last_rc
# A tracker that rejects the call and echoes the key: through a CLI and through the MCP server.
run rejected "$validate" --ledger 7 --store itsaplan --project APIPE --base "http://127.0.0.1:$fport/reject" --key-file "$keyfile"
rejected_rc=$last_rc
printf '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"store_read_node","arguments":{"id":"7","store":{"kind":"itsaplan","project":"APIPE","base":"http://127.0.0.1:%s/reject","keyFile":"%s"}}}}\n' "$fport" "$keyfile" \
  | FR108_RECORD="$tmp/mcp.record.json" timeout 60 bun --preload "$tmp/record.ts" "$server" >"$tmp/mcp.out" 2>"$tmp/mcp.err"

reached() { [ "$1" -gt 0 ]; }
expect "validate-quotes.js reads the ledger with the named key file: its request reaches the fake upstream" reached "$validate_new"
expect "check-review.js reads the store with the named key file: its request reaches the fake upstream" reached "$review_new"
rejected() { [ "$rejected_rc" -ne 0 ] && grep -q '"isError":true' "$tmp/mcp.out" && grep -q '\[key\]' "$tmp/mcp.out"; }
expect "a rejected call fails, and the echoed key is replaced" rejected
fetch_refused() {
  [ "$fetch_rc" -ne 0 ] && [ "$fetch_new" -eq 0 ] && grep -q "owner step" "$tmp/fetch-itsaplan-openapi.err" && ! grep -q ENOENT "$tmp/fetch-itsaplan-openapi.err"
}
expect "fetch-itsaplan-openapi.js refuses as an owner step, reads no key file and sends no request" fetch_refused
records() { [ -s "$tmp/validate-quotes.record.json" ] && [ -s "$tmp/check-review.record.json" ] && [ -s "$tmp/fetch-itsaplan-openapi.record.json" ]; }
expect "each program ran under the recorder" records

no_sentinel_in_argv_env() { ! grep -qF -- "$sentinel" "$tmp"/*.record.json; }
expect "the sentinel is in no argument or environment variable of any program run" no_sentinel_in_argv_env
no_sentinel_in_output() {
  ! grep -qF -- "$sentinel" "$tmp"/validate-quotes.out "$tmp"/validate-quotes.err "$tmp"/check-review.out "$tmp"/check-review.err \
    "$tmp"/fetch-itsaplan-openapi.out "$tmp"/fetch-itsaplan-openapi.err "$tmp"/rejected.out "$tmp"/rejected.err "$tmp"/mcp.out "$tmp"/mcp.err
}
expect "the sentinel is in no output of any program run" no_sentinel_in_output
no_sentinel_in_console() { ! grep -qF -- "$sentinel" "$tmp/upstream.out"; }
expect "the sentinel is in no output of the fake upstream's console" no_sentinel_in_console
fake_ok() {
  python3 -I - "$upstream_log" "$sentinel" <<'PY'
import json, sys
rows = [json.loads(line) for line in open(sys.argv[1]) if line.strip()]
key = sys.argv[2]
assert rows, "the fake saw no request"
assert all(r["headers"].get("x-api-key") == key for r in rows), "a request without the sentinel as x-api-key"
assert not any(key in v for r in rows for k, v in r["headers"].items() if k != "x-api-key"), "the sentinel is in another header"
assert not any(key in r["path"] + r["body"] for r in rows), "the sentinel is in a path or body"
PY
}
expect "the fake upstream sees the sentinel only as x-api-key, in no path, body or other header" fake_ok

if [ "$fails" -eq 0 ]; then echo "all key checks passed"; exit 0; fi
echo "$fails check(s) failed"
exit 1
