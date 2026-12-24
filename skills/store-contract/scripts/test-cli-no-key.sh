#!/usr/bin/env bash
# Oracle for FR-108 (S-006, T-006b): the CLIs that reach the tracker do not read its key. None of post-facts.js,
# validate-run.js, check-study.ts, check-boundary.ts or build-index.ts opens a key file or takes --key-file or --key; each
# reaches the tracker through the store daemon, with the daemon's token and port. A temporary daemon home (port 0) and a
# fake upstream stand in for the tracker, and the sentinel key is in the daemon's key file only. Nothing contacts a real
# tracker. Checks: (1) a grep finds no key handling in the five CLIs; (2) post-facts.js, run against the daemon, writes its
# note, and the fake upstream receives the sentinel only as x-api-key. (3) FR-129 item mode: post-facts.js --as-items, run
# against a fake daemon that holds no key, creates its items and links through the daemon, and the key reaches no output or request.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
postfacts="$here/skills/evidence-study/scripts/post-facts.js"
clis=(
  "$postfacts"
  "$here/skills/evidence-study/scripts/validate-run.js"
  "$here/skills/store-contract/scripts/check-study.ts"
  "$here/skills/store-contract/scripts/check-boundary.ts"
  "$here/skills/store-contract/scripts/build-index.ts"
)
daemon="$here/skills/store-contract/scripts/store-daemon.ts"
tmp="$(tmpdir)"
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

# (3) Item mode (FR-129, T-005). The fake daemon answers the four store tools the writer uses, requires the daemon's bearer
# token from its token file, and records every request. It holds no key: its config names the key file, as the real daemon's
# does, and the writer reads only the port from that config. The sentinel is in the writer's environment and in the key file.
items_home="$tmp/items-home"; mkdir -p "$items_home"
printf 'fake-daemon-%s\n' "$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')" > "$items_home/token"
daemon_token="$(cat "$items_home/token")"
cat > "$tmp/fake-daemon.ts" <<'TS'
// argv: <home> <request log> <key file>. Writes config.json (the port, and the key file the config names) into the home.
import fs from "node:fs";
import path from "node:path";
const [home, log, keyFile] = process.argv.slice(2);
const token = fs.readFileSync(path.join(home, "token"), "utf8").trim();
// The ledger (node 7) and a cited issue (APIPE-272, node 11) stand in for the store. Created items join the list.
const nodes: { id: string; identifier: string; title: string; parentId: string | null }[] = [
  { id: "7", identifier: "APIPE-7", title: "Evidence ledger", parentId: null },
  { id: "11", identifier: "APIPE-272", title: "The store speaks MCP", parentId: null },
];
const linkIds = new Map<string, string>();
let nextId = 100;
const tools: Record<string, (a: any) => unknown> = {
  store_list_nodes: (a) => ({ complete: true, nodes: a.parent === undefined ? nodes : nodes.filter((n) => n.parentId === a.parent) }),
  store_list_notes: () => ({ complete: true, notes: [] }),
  store_create_node: (a) => {
    nextId += 1;
    const id = String(nextId);
    nodes.push({ id, identifier: `APIPE-${id}`, title: a.title, parentId: a.parent });
    return { id };
  },
  store_link_nodes: (a) => {
    const key = [a.source, a.target].sort().join("|");
    const created = !linkIds.has(key);
    if (created) linkIds.set(key, `link-${linkIds.size + 1}`);
    return { linkId: linkIds.get(key), created };
  },
};
const server = Bun.serve({
  hostname: "127.0.0.1",
  port: 0,
  async fetch(req) {
    const body = await req.text();
    const rpc = JSON.parse(body || "{}");
    const name: string = rpc.params?.name ?? "";
    const authorized = req.headers.get("authorization") === `Bearer ${token}`;
    let result: unknown = { isError: true, content: [{ type: "text", text: "the bearer token is missing or wrong" }] };
    if (authorized && rpc.method === "tools/call") {
      result = Object.hasOwn(tools, name)
        ? { content: [{ type: "text", text: JSON.stringify(tools[name](rpc.params.arguments)) }] }
        : { isError: true, content: [{ type: "text", text: `the fake daemon has no tool ${name}` }] };
    }
    fs.appendFileSync(log, `${JSON.stringify({ method: req.method, path: new URL(req.url).pathname, headers: Object.fromEntries(req.headers), tool: name || null, args: rpc.params?.arguments ?? null, result, body })}\n`);
    return Response.json({ jsonrpc: "2.0", id: rpc.id ?? null, result }, { status: authorized ? 200 : 401 });
  },
});
fs.writeFileSync(path.join(home, "config.json"), `${JSON.stringify({ port: server.port, projects: { APIPE: { base: `http://127.0.0.1:${server.port}`, keyFile } } })}\n`);
console.log(`fake daemon listening on ${server.port}`);
TS
items_log="$tmp/items-daemon.log"; : > "$items_log"
bun "$tmp/fake-daemon.ts" "$items_home" "$items_log" "$tmp/key" >"$tmp/fake-daemon.out" 2>&1 &
for _ in $(seq 100); do grep -q "fake daemon listening on" "$tmp/fake-daemon.out" 2>/dev/null && break; sleep 0.1; done
iport="$(sed -n 's/.*fake daemon listening on \([0-9]*\).*/\1/p' "$tmp/fake-daemon.out")"
[ -n "$iport" ] || { echo "FAIL: the fake daemon did not start"; cat "$tmp/fake-daemon.out"; exit 1; }

# The ledger: two facts and a source entry (S1.1), which item mode skips. F1.1 cites APIPE-272; F1.2 cites nothing.
printf '### F1.1 The store speaks MCP\nGrade: A\nSources: fixture\nCites: APIPE-272\n\n### F1.2 The daemon holds the key\nGrade: B\nSources: fixture\n\n### S1.1 A source entry\nSources: fixture\n' > "$tmp/items-ledger.md"
# A ledger whose one fact cites an issue the store does not have.
printf '### F2.1 A fact citing an issue that is not in the store\nGrade: C\nSources: fixture\nCites: APIPE-999\n' > "$tmp/refuse-ledger.md"

ITSAPLAN_API_KEY="$sentinel" CKSTACK_DAEMON_HOME="$items_home" timeout 60 bun "$postfacts" --as-items --ledger "$tmp/items-ledger.md" --node 7 \
  --store itsaplan --project APIPE --base "http://127.0.0.1:$iport" >"$tmp/items.out" 2>"$tmp/items.err"
items_rc=$?
cp "$items_log" "$tmp/items-run1.log"
ITSAPLAN_API_KEY="$sentinel" CKSTACK_DAEMON_HOME="$items_home" timeout 60 bun "$postfacts" --as-items --ledger "$tmp/items-ledger.md" --node 7 \
  --store itsaplan --project APIPE --base "http://127.0.0.1:$iport" >"$tmp/items-again.out" 2>"$tmp/items-again.err"
again_rc=$?
ITSAPLAN_API_KEY="$sentinel" CKSTACK_DAEMON_HOME="$items_home" timeout 60 bun "$postfacts" --as-items --ledger "$tmp/refuse-ledger.md" --node 7 \
  --store itsaplan --project APIPE --base "http://127.0.0.1:$iport" >"$tmp/refuse.out" 2>"$tmp/refuse.err"
refuse_rc=$?
timeout 60 bun "$postfacts" --as-items --ledger "$tmp/items-ledger.md" --node 7 --store files --store-dir "$tmp/files" >"$tmp/usage.out" 2>"$tmp/usage.err"
usage_rc=$?

items_run() { [ "$items_rc" -eq 0 ] && grep -qx "created 2: F1.1, F1.2" "$tmp/items.out" && grep -qx "resumed 0" "$tmp/items.out" \
  && grep -qx "linked 1: F1.1 -> APIPE-272" "$tmp/items.out" && grep -qx "refused 0" "$tmp/items.out"; }
expect "item mode: --as-items posts through the daemon (exit 0; created 2, linked 1, refused 0)" items_run

items_skips_sources() { grep -qx "skipped S1.1 (source entries: item mode posts facts only)" "$tmp/items.out"; }
expect "item mode: the source entry S1.1 is skipped and named, not posted" items_skips_sources

# The first run's requests: two creates under the ledger, one relates link from the first item to APIPE-272, and no note.
items_requests() {
  python3 -I - "$tmp/items-run1.log" "$daemon_token" <<'PY'
import json, sys
rows = [json.loads(line) for line in open(sys.argv[1]) if line.strip()]
token = sys.argv[2]
assert rows, "the fake daemon saw no request"
assert all(r["path"] == "/mcp" for r in rows), "a request went to another path"
assert all(r["headers"].get("authorization") == f"Bearer {token}" for r in rows), "a request without the daemon token"
calls = [r for r in rows if r["tool"]]
strip = lambda a: {k: v for k, v in a.items() if k != "store"}
tools = [r["tool"] for r in calls]
assert "store_append_note" not in tools, "a note was written in item mode"
creates = [r for r in calls if r["tool"] == "store_create_node"]
assert len(creates) == 2, f"expected 2 creates, saw {len(creates)}"
assert all(strip(r["args"])["parent"] == "7" for r in creates), "an item was not created under the ledger"
ids = {strip(r["args"])["title"]: json.loads(r["result"]["content"][0]["text"])["id"] for r in creates}
f11 = next(v for t, v in ids.items() if t.startswith("F1.1 "))
links = [strip(r["args"]) for r in calls if r["tool"] == "store_link_nodes"]
assert links == [{"source": f11, "target": "11"}], f"links: {links}"
PY
}
expect "item mode: the daemon got two creates under the ledger and one relates link to APIPE-272, and no note" items_requests

items_rerun() { [ "$again_rc" -eq 0 ] && grep -qx "created 0" "$tmp/items-again.out" && grep -qx "resumed 2: F1.1, F1.2" "$tmp/items-again.out" \
  && grep -qx "linked 0" "$tmp/items-again.out" && grep -qx "refused 0" "$tmp/items-again.out"; }
expect "item mode: a rerun creates no item and no link (exit 0; created 0, resumed 2, linked 0)" items_rerun

items_refused() { [ "$refuse_rc" -eq 1 ] && grep -qx "created 0" "$tmp/refuse.out" && grep -qx "refused 1" "$tmp/refuse.out" \
  && grep -qF "F2.1 cites APIPE-999" "$tmp/refuse.out"; }
expect "item mode: a fact citing an unknown issue is refused and named (exit 1; nothing created for it)" items_refused

items_usage() { [ "$usage_rc" -eq 2 ]; }
expect "item mode: --as-items with a files store is a usage error (exit 2)" items_usage

no_key_items() { ! grep -qF -- "$sentinel" "$tmp/items.out" "$tmp/items.err" "$tmp/items-again.out" "$tmp/items-again.err" \
  "$tmp/refuse.out" "$tmp/refuse.err" "$tmp/usage.out" "$tmp/usage.err" "$items_log" "$tmp/fake-daemon.out"; }
expect "item mode: the key in the environment and in the key file reaches no output or request" no_key_items

if [ "$fails" -eq 0 ]; then echo "all no-key checks passed"; exit 0; fi
echo "$fails check(s) failed"
exit 1
