#!/usr/bin/env bash
# Oracle for FR-011 slice 4: the store MCP server lists the store tools, reads and searches a seeded files store,
# and an appended note is visible to the next read. Everything goes over stdio, as an MCP client would use it.
set -u
here="$(cd "$(dirname "$0")/.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
store="$here/skills/store-contract/scripts/study-store.ts"
server="$here/skills/store-contract/scripts/store-mcp.ts"
tmp="$(tmpdir)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT
# The shim is a front for a store daemon, so the daemon starts first, on a temporary home and a port it picks.
home="$tmp/home"; mkdir -p "$home"; echo '{"port": 0}' > "$home/config.json"
CKSTACK_DAEMON_HOME="$home" bun "$here/skills/store-contract/scripts/store-daemon.ts" > "$tmp/daemon.log" 2>&1 &
for _ in $(seq 200); do grep -q "listening on" "$tmp/daemon.log" && break; sleep 0.1; done
grep -q "listening on" "$tmp/daemon.log" || { echo "FAIL: the store daemon did not start"; cat "$tmp/daemon.log"; exit 1; }
bun_eval 'require("fs").writeFileSync(argv[0], JSON.stringify({nodes:[{id:"1",title:"[STUDY] mcp fixture",parent:null,labels:[],body:""},{id:"3",title:"[LEDGER] Facts",parent:"1",labels:["ledger"],body:""}],notes:[{nodeId:"3",id:"3-1",body:"**F1.1** the store speaks MCP",replyTo:null}],documents:[]}))' "$tmp/seed.json"
bun "$store" --seed "$tmp/store" "$tmp/seed.json" >/dev/null || { echo "seed failed"; exit 1; }
out="$(printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
  '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"store_search_notes","arguments":{"text":"speaks mcp","store":{"kind":"files","dir":"'"$tmp/store"'"}}}}' \
  '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"store_append_note","arguments":{"nodeId":"3","body":"**F1.2** appended over MCP","store":{"kind":"files","dir":"'"$tmp/store"'"}}}}' \
  '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"store_list_notes","arguments":{"nodeId":"3","store":{"kind":"files","dir":"'"$tmp/store"'"}}}}' \
  | CKSTACK_DAEMON_HOME="$home" bun "$server")"
printf '%s\n' "$out" > "$tmp/out.jsonl"
python3 - "$tmp/out.jsonl" <<'PY' || { echo "FAIL: MCP responses did not meet the oracle"; cat "$tmp/out.jsonl"; exit 1; }
import json, sys
rows = {}
for line in open(sys.argv[1]):
    if line.strip():
        m = json.loads(line); rows[m["id"]] = m
assert rows[1]["result"]["serverInfo"]["name"] == "study-store", "initialize"
names = {t["name"] for t in rows[2]["result"]["tools"]}
want = {"store_list_nodes","store_read_node","store_list_notes","store_append_note","store_list_documents","store_read_document","store_write_document","store_search_nodes","store_search_notes","store_search_documents"}
assert want <= names, f"missing tools: {sorted(want - names)}"
hits = json.loads(rows[3]["result"]["content"][0]["text"])
assert [n["nodeId"] + "/" + n["id"] for n in hits["notes"]] == ["3/3-1"], hits
assert not rows[4].get("result", {}).get("isError"), rows[4]
notes = json.loads(rows[5]["result"]["content"][0]["text"])["notes"]
assert any("appended over MCP" in n["body"] for n in notes), notes
print(f"store MCP: {len(names)} tools; search found the seeded note; an appended note is read back")
PY
