#!/usr/bin/env bash
# Oracle for FR-108 (S-006; DEC-001, DEC-005): no session is given the tracker key, and no program but the store daemon holds
# its value. A sentinel is planted in the key file that the daemon's config names (projects.APIPE.keyFile), and the daemon reads
# it at start. The programs under test reach the tracker through the daemon, with its home's bearer token and port, and name
# no key. The sentinel must appear in no argument, environment variable or output of those programs or of the daemon's log,
# and the fake upstream must see it only as the x-api-key header. A temporary daemon home and a fake upstream stand in for the
# tracker; nothing contacts a real one.
set -u
here="$(cd "$(dirname "$0")/.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
validate="$here/skills/evidence-study/scripts/validate-quotes.js"
review="$here/skills/evidence-study/scripts/check-review.js"
fetcher="$here/scripts/fetch-itsaplan-openapi.js"
daemon="$here/skills/store-contract/scripts/store-daemon.ts"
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

# The daemon: a temporary home, port 0, and a config that gives project APIPE its base (the fake) and the key file above.
home="$tmp/home"; mkdir -p "$home"
printf '{"port": 0, "projects": {"APIPE": {"base": "http://127.0.0.1:%s", "keyFile": "%s"}}}\n' "$fport" "$keyfile" > "$home/config.json"
CKSTACK_DAEMON_HOME="$home" bun "$daemon" >"$tmp/daemon.log" 2>&1 &
for _ in $(seq 200); do grep -q "listening on" "$tmp/daemon.log" 2>/dev/null && break; sleep 0.1; done
grep -q "listening on" "$tmp/daemon.log" || { echo "FAIL: the store daemon did not start"; exit 1; }

# The recorder, preloaded into each program: it writes the program's argument vector and environment to a file, which the checks read.
cat > "$tmp/record.ts" <<'TS'
import fs from "node:fs";
fs.writeFileSync(process.env.FR108_RECORD ?? "", JSON.stringify({ argv: process.argv, env: process.env }));
TS

# run <name> <program> <args...>: runs one program with the daemon's home and the recorder. It sets last_rc (the exit code)
# and last_new (the requests the program caused at the fake upstream).
run() {
  local name="$1"; shift
  local before
  before="$(wc -l < "$upstream_log")"
  FR108_RECORD="$tmp/$name.record.json" CKSTACK_DAEMON_HOME="$home" timeout 60 bun --preload "$tmp/record.ts" "$@" >"$tmp/$name.out" 2>"$tmp/$name.err"
  last_rc=$?
  last_new=$(( $(wc -l < "$upstream_log") - before ))
}

run validate-quotes "$validate" --ledger 7 --store itsaplan --project APIPE --base "http://127.0.0.1:$fport"
validate_new=$last_new
run check-review "$review" --root 7 --store itsaplan --project APIPE --base "http://127.0.0.1:$fport"
review_new=$last_new
run fetch-itsaplan-openapi "$fetcher" --base "http://127.0.0.1:$fport" --key-file "$tmp/absent-key" --out "$tmp/openapi.json"
fetch_new=$last_new
fetch_rc=$last_rc

reached() { [ "$1" -gt 0 ]; }
expect "validate-quotes.js reads the ledger through the daemon: its request reaches the fake upstream" reached "$validate_new"
expect "check-review.js reads the store through the daemon: its request reaches the fake upstream" reached "$review_new"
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
    "$tmp"/fetch-itsaplan-openapi.out "$tmp"/fetch-itsaplan-openapi.err
}
expect "the sentinel is in no output of any program run" no_sentinel_in_output
no_sentinel_in_daemon() { ! grep -qF -- "$sentinel" "$tmp/daemon.log" "$tmp/upstream.out"; }
expect "the sentinel is in no output of the daemon" no_sentinel_in_daemon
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

if [ "$fails" -eq 0 ]; then echo "all no-key checks passed"; exit 0; fi
echo "$fails check(s) failed"
exit 1
