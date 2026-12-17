#!/usr/bin/env bash
# Oracle for FR-108 (S-006, T-006b): the CLIs that reach the tracker do not read its key. None of post-facts.js,
# validate-run.js, check-study.ts, check-boundary.ts or build-index.ts opens a key file or takes --key-file or --key; each
# reaches the tracker through the store daemon, with the daemon's token and port. A temporary daemon home (port 0) and a
# fake upstream stand in for the tracker, and the sentinel key is in the daemon's key file only. Nothing contacts a real
# tracker. Checks: (1) a grep finds no key handling in the five CLIs; (2) post-facts.js, run against the daemon, writes its
# note, and the fake upstream receives the sentinel only as x-api-key.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd)"
postfacts="$here/skills/evidence-study/scripts/post-facts.js"
clis=(
  "$postfacts"
  "$here/skills/evidence-study/scripts/validate-run.js"
  "$here/skills/store-contract/scripts/check-study.ts"
  "$here/skills/store-contract/scripts/check-boundary.ts"
  "$here/skills/store-contract/scripts/build-index.ts"
)
daemon="$here/skills/store-contract/scripts/store-daemon.ts"
tmp="$(mktemp -d)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT
fails=0
expect() { if "${@:2}"; then echo "ok:   $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }

# (1) None of the five opens a key file, or accepts --key-file or --key. The grep lists any line that handles a key.
no_key_handling() { ! grep -nE -- 'key-file|keyFile|--key|API_KEY|TOKEN_FILE|KEY_FILE|arg\("key"' "${clis[@]}"; }
expect "none of the five CLIs opens a key file or takes --key-file or --key" no_key_handling

# The fake upstream: logs each request (path, headers, body) and answers an issue's feed as empty and add_comment with an id.
cat > "$tmp/fake-upstream.ts" <<'TS'
import fs from "node:fs";
const log = process.argv[2];
let next = 9000;
const server = Bun.serve({
  hostname: "127.0.0.1",
  port: 0,
  async fetch(req) {
    const url = new URL(req.url);
    const body = await req.text();
    fs.appendFileSync(log, `${JSON.stringify({ method: req.method, path: url.pathname, headers: Object.fromEntries(req.headers), body })}\n`);
    if (req.method === "GET" && /^\/api\/issues\/[^/]+\/feed$/.test(url.pathname)) return Response.json({ items: [], nextCursor: null });
    if (req.method === "POST" && url.pathname === "/api/mcp") {
      const rpc = JSON.parse(body);
      if (rpc.params?.name === "add_comment") {
        next += 1;
        return Response.json({ jsonrpc: "2.0", id: rpc.id, result: { content: [{ type: "text", text: JSON.stringify({ id: next }) }] } });
      }
    }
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

# The sentinel: written to the daemon's key file only. The daemon reads it; no CLI and no output may show it.
sentinel="SENTINEL-KEY-$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
printf '%s\n' "$sentinel" > "$tmp/key"
chmod 600 "$tmp/key"

# The daemon: a temporary home, port 0, and a config that gives project APIPE its base (the fake) and its key file.
home="$tmp/home"; mkdir -p "$home"
printf '{"port": 0, "projects": {"APIPE": {"base": "http://127.0.0.1:%s", "keyFile": "%s"}}}\n' "$fport" "$tmp/key" > "$home/config.json"
CKSTACK_DAEMON_HOME="$home" bun "$daemon" >"$tmp/daemon.log" 2>&1 &
for _ in $(seq 200); do grep -q "listening on" "$tmp/daemon.log" 2>/dev/null && break; sleep 0.1; done
grep -q "listening on" "$tmp/daemon.log" || { echo "FAIL: the store daemon did not start"; cat "$tmp/daemon.log"; exit 1; }

# (2) post-facts.js, run against the daemon, posts its one fact. It names no key, and the daemon's home is the only way in.
printf '### F1.1 The store speaks MCP\nGrade: A\nSources: fixture\n' > "$tmp/ledger.md"
CKSTACK_DAEMON_HOME="$home" timeout 60 bun "$postfacts" --ledger "$tmp/ledger.md" --node 7 --store itsaplan --project APIPE \
  --base "http://127.0.0.1:$fport" --pace 0 >"$tmp/post.out" 2>"$tmp/post.err"
post_rc=$?
posted() { [ "$post_rc" -eq 0 ] && grep -qx "posted 1" "$tmp/post.out"; }
expect "post-facts.js run against the daemon writes its note (exit 0, posted 1)" posted

# The fake saw requests; each carried the sentinel as x-api-key and nowhere else; and the note landed as an add_comment.
fake_ok() {
  python3 -I - "$upstream_log" "$sentinel" <<'PY'
import json, sys
rows = [json.loads(line) for line in open(sys.argv[1]) if line.strip()]
key = sys.argv[2]
assert rows, "the fake saw no request"
assert all(r["headers"].get("x-api-key") == key for r in rows), "a request without the key as x-api-key"
assert not any(key in v for r in rows for k, v in r["headers"].items() if k != "x-api-key"), "the key is in another header"
assert not any(key in r["path"] + r["body"] for r in rows), "the key is in a path or body"
assert any(r["path"] == "/api/mcp" and '"add_comment"' in r["body"] and "**F1.1**" in r["body"] for r in rows), "no note was written"
PY
}
expect "the fake upstream receives the sentinel only as x-api-key, and the note is written" fake_ok

no_key_out() { ! grep -qF -- "$sentinel" "$tmp/post.out" "$tmp/post.err" "$tmp/daemon.log"; }
expect "the sentinel is in no output of the CLI or the daemon" no_key_out

if [ "$fails" -eq 0 ]; then echo "all no-key checks passed"; exit 0; fi
echo "$fails check(s) failed"
exit 1
