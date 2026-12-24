#!/usr/bin/env bash
# S-004 (validation): the store daemon checks every JSON-RPC message and every tool's arguments with the Valibot schemas
# before anything runs. A failing message or argument gets JSON-RPC error -32602 (text that is not JSON gets -32700, an
# unknown method -32601), and nothing runs, so the rejected writes leave the store as it was. A valid write still runs.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
daemon="$here/skills/store-contract/scripts/store-daemon.ts"
tmp="$(tmpdir)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT
fails=0
expect() { if "${@:2}"; then echo "ok:   $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }
refuses() { ! "$@"; }
json_is() { python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); sys.exit(0 if eval(sys.argv[2]) else 1)' "$1" "$2" 2>/dev/null; }
notes_are() { json_is "$1" "len(json.loads(d['result']['content'][0]['text'])['notes']) == $2"; }
start() { # start <home> <log>: starts the daemon on its configured port, and waits until it listens or exits
  CKSTACK_DAEMON_HOME="$1" bun "$daemon" >"$2" 2>&1 &
  local pid=$!
  for _ in $(seq 200); do grep -q "listening on" "$2" && return 0; kill -0 "$pid" 2>/dev/null || return 1; sleep 0.1; done
  return 1
}
post() { curl -s --max-time 15 -o "$2" -X POST --data-binary "$3" "${@:4}" "$1"; }
call() { printf '{"jsonrpc":"2.0","id":%s,"method":"tools/call","params":{"name":"%s","arguments":%s}}' "$1" "$2" "$3"; }
reject() { # reject <label> <body> <code>: the daemon refuses the message with that JSON-RPC code, and no result
  post "$base" "$tmp/reject.json" "$2" "${auth[@]}"
  expect "$1: JSON-RPC error $3, no result" json_is "$tmp/reject.json" "d.get('error', {}).get('code') == $3 and 'result' not in d"
}

store_dir="$tmp/store"
echo '{"nodes":[{"id":"1","title":"[STUDY] args fixture","parent":null,"labels":[],"body":""},{"id":"3","title":"[LEDGER] Facts","parent":"1","labels":["ledger"],"body":""}],"notes":[{"nodeId":"3","id":"3-1","body":"**F1.1** seeded","replyTo":null}],"documents":[]}' > "$tmp/seed.json"
bun "$here/skills/store-contract/scripts/study-store.ts" --seed "$store_dir" "$tmp/seed.json" >/dev/null 2>&1 || { echo "FAIL: could not seed the fixture store"; exit 1; }
store="{\"kind\":\"files\",\"dir\":\"$store_dir\"}"

# Daemon: loopback, port 0, so it picks a port and writes it back. Never the default port.
home="$tmp/home"; mkdir -p "$home"; echo '{"port": 0}' > "$home/config.json"
start "$home" "$tmp/d.log" || { echo "FAIL: the daemon did not start on port 0"; cat "$tmp/d.log"; exit 1; }
base="http://127.0.0.1:$(sed -n 's/.*listening on [0-9.]*:\([0-9]*\).*/\1/p' "$tmp/d.log")/mcp"
auth=(-H "Authorization: Bearer $(cat "$home/token")" -H "Content-Type: application/json")

post "$base" "$tmp/tools.json" '{"jsonrpc":"2.0","id":30,"method":"tools/list"}' "${auth[@]}"
# The access table's tool names, from store-tools.ts: the table the daemon serves its tools from (FR-116).
table="$(bun -e "import { STORE_TOOLS } from '$here/skills/store-contract/scripts/store-tools.ts'; console.log(JSON.stringify(STORE_TOOLS.map((t) => t.name)))")"
# served_ok <tools.json>: the served names are exactly the access table's names (sorted, so a duplicate is refused too), and each has an input schema.
# The self-test below runs the same check on a swapped list.
served_ok() { json_is "$1" "sorted(t['name'] for t in d['result']['tools']) == sorted($table) and all('inputSchema' in t for t in d['result']['tools'])"; }
expect "tools/list serves exactly the access table's tools, each with an input schema" served_ok "$tmp/tools.json"
# Self-test: one required name swapped for another keeps the count at 22, so the check must refuse the list.
swapped="$tmp/tools-swapped.json"
python3 -I -c '
import json, sys
d = json.load(open(sys.argv[1]))
for t in d["result"]["tools"]:
    if t["name"] == "inbox_archive": t["name"] = "inbox_purge"
json.dump(d, open(sys.argv[2], "w"))
' "$tmp/tools.json" "$swapped"
expect "the tools/list check refuses a list with inbox_archive swapped for inbox_purge" refuses served_ok "$swapped"
post "$base" "$tmp/ping.json" '{"jsonrpc":"2.0","id":31,"method":"ping"}' "${auth[@]}"
expect "ping is answered with an empty result" json_is "$tmp/ping.json" "d.get('result') == {}"

# Messages the envelope schema refuses.
reject "text that is not JSON" 'not json' -32700
reject "a message without jsonrpc" '{"id":3,"method":"ping"}' -32602
reject "jsonrpc 1.0" '{"jsonrpc":"1.0","id":4,"method":"ping"}' -32602
reject "a null id" '{"jsonrpc":"2.0","id":null,"method":"ping"}' -32602
reject "a method that is not a string" '{"jsonrpc":"2.0","id":5,"method":7}' -32602
reject "a JSON-RPC batch" '[{"jsonrpc":"2.0","id":6,"method":"ping"}]' -32602
reject "initialize without protocolVersion" '{"jsonrpc":"2.0","id":7,"method":"initialize","params":{"capabilities":{}}}' -32602
reject "tools/call without a name" '{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"arguments":{}}}' -32602
reject "tools/call with arguments as a list" '{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"store_list_nodes","arguments":[]}}' -32602
reject "an unknown method" '{"jsonrpc":"2.0","id":10,"method":"tools/delete"}' -32601

# Tool arguments the tool's Valibot schema refuses.
reject "a store with no kind" "$(call 11 store_list_nodes "{\"store\":{\"dir\":\"$store_dir\"}}")" -32602
reject "a store of an unknown kind" "$(call 12 store_list_nodes "{\"store\":{\"kind\":\"sqlite\",\"dir\":\"$store_dir\"}}")" -32602
reject "an itsaplan store (not served before S-006)" "$(call 13 store_list_nodes '{"store":{"kind":"itsaplan","project":"p","base":"https://example.invalid"}}')" -32602
reject "a files store with no dir" "$(call 14 store_list_nodes '{"store":{"kind":"files"}}')" -32602
reject "a read with no id" "$(call 15 store_read_node "{\"store\":$store}")" -32602
reject "a read whose id is a number" "$(call 16 store_read_node "{\"store\":$store,\"id\":3}")" -32602
reject "a note with no body" "$(call 17 store_append_note "{\"store\":$store,\"nodeId\":\"3\"}")" -32602
reject "a note whose body is a number" "$(call 18 store_append_note "{\"store\":$store,\"nodeId\":\"3\",\"body\":5}")" -32602
reject "a document write whose version is text" "$(call 19 store_write_document "{\"store\":$store,\"id\":\"d1\",\"text\":\"x\",\"version\":\"1\"}")" -32602

# A valid write runs. The store then holds two notes, so the rejected writes above ran nothing.
post "$base" "$tmp/write.json" "$(call 20 store_append_note "{\"store\":$store,\"nodeId\":\"3\",\"body\":\"**F9.1** a valid append\"}")" "${auth[@]}"
post "$base" "$tmp/count.json" "$(call 21 store_list_notes "{\"store\":$store,\"nodeId\":\"3\"}")" "${auth[@]}"
expect "the rejected writes ran nothing, and the valid write is read back (two notes)" notes_are "$tmp/count.json" 2

if [ "$fails" -ne 0 ]; then echo "store daemon argument validation: $fails check(s) failed"; exit 1; fi
echo "store daemon argument validation: every check passed"
