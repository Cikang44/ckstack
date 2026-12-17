#!/usr/bin/env bash
# S-004 (validation): the store daemon checks every JSON-RPC message and every tool's arguments with the Valibot schemas
# before anything runs. A message or argument that fails gets JSON-RPC error -32602 (text that is not JSON gets -32700,
# and an unknown method gets -32601), and nothing runs: a refused write leaves the store as it was. A valid message still
# runs. Everything runs on a temporary CKSTACK_DAEMON_HOME with port 0.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd)"
daemon="$here/skills/store-contract/scripts/store-daemon.ts"
tmp="$(mktemp -d)"
pids=()
cleanup() {
  for pid in ${pids[@]+"${pids[@]}"}; do kill "$pid" 2>/dev/null; done
  rm -rf "$tmp"
}
trap cleanup EXIT

fails=0
expect() { # expect <label> <command...>: passes when the command exits 0
  local label="$1"; shift
  if "$@"; then echo "ok:   $label"; else echo "FAIL: $label"; fails=$((fails + 1)); fi
}
json_is() { # json_is <file> <expression over d>: exits 0 when the expression holds for the parsed JSON
  python3 -I -c 'import json, sys
try:
    d = json.load(open(sys.argv[1]))
    sys.exit(0 if eval(sys.argv[2]) else 1)
except Exception:
    sys.exit(1)' "$1" "$2"
}
notes_are() { # notes_are <file> <n>: a store_list_notes reply holds exactly n notes
  json_is "$1" "len(json.loads(d['result']['content'][0]['text'])['notes']) == $2"
}
start_daemon() { # start_daemon <home> <log>: starts the daemon on its configured port and waits until it listens or exits
  local home="$1" log="$2"
  CKSTACK_DAEMON_HOME="$home" bun "$daemon" >"$log" 2>&1 &
  DAEMON_PID=$!
  pids+=("$DAEMON_PID")
  for _ in $(seq 1 200); do
    grep -q "listening on" "$log" 2>/dev/null && return 0
    kill -0 "$DAEMON_PID" 2>/dev/null || return 1
    sleep 0.1
  done
  return 1
}
post() { # post <url> <out> <body> [curl args...]: one POST; prints the HTTP status, or 000 when nothing answered
  local url="$1" out="$2" body="$3"; shift 3
  rm -f "$out"
  local code
  code="$(curl -sS --max-time 15 -o "$out" -w '%{http_code}' -X POST --data-binary "$body" "$@" "$url" 2>>"$tmp/curl.err")" || true
  echo "${code:-000}"
}
call() { # call <id> <tool> <arguments JSON>: one tools/call message
  printf '{"jsonrpc":"2.0","id":%s,"method":"tools/call","params":{"name":"%s","arguments":%s}}' "$1" "$2" "$3"
}
reject_case() { # reject_case <label> <body> <code>: the daemon refuses the message with that JSON-RPC code, with no result
  local label="$1" body="$2" code="$3"
  post "$base" "$tmp/reject.json" "$body" "${auth[@]}" >/dev/null
  expect "$label: JSON-RPC error $code, no result" json_is "$tmp/reject.json" "d.get('error', {}).get('code') == $code and 'result' not in d"
}

# A seeded files store: one study, a ledger node, and one note.
store_dir="$tmp/store"
printf '%s\n' '{"nodes":[{"id":"1","title":"[STUDY] args fixture","parent":null,"labels":[],"body":""},{"id":"3","title":"[LEDGER] Facts","parent":"1","labels":["ledger"],"body":""}],"notes":[{"nodeId":"3","id":"3-1","body":"**F1.1** seeded","replyTo":null}],"documents":[]}' > "$tmp/seed.json"
if ! bun "$here/skills/store-contract/scripts/study-store.ts" --seed "$store_dir" "$tmp/seed.json" >/dev/null 2>&1; then
  echo "FAIL: could not seed the fixture store"; exit 1
fi
store="{\"kind\":\"files\",\"dir\":\"$store_dir\"}"
list_notes="$(call 3 store_list_notes "{\"store\":$store,\"nodeId\":\"3\"}")"

# Daemon: loopback, port 0. config.json says 0, so the daemon picks a port and writes it back. Never the default port.
home="$tmp/home"
mkdir -p "$home"
printf '{"port": 0}\n' > "$home/config.json"
if ! start_daemon "$home" "$tmp/d.log"; then
  echo "FAIL: the daemon did not start on port 0"; cat "$tmp/d.log" 2>/dev/null; exit 1
fi
port="$(sed -n 's/.*listening on [0-9.]*:\([0-9]*\).*/\1/p' "$tmp/d.log" | head -n 1)"
base="http://127.0.0.1:$port/mcp"
auth=(-H "Authorization: Bearer $(cat "$home/token" 2>/dev/null)" -H "Content-Type: application/json")

tools='{"jsonrpc":"2.0","id":30,"method":"tools/list"}'
s="$(post "$base" "$tmp/tools.json" "$tools" "${auth[@]}")"
expect "tools/list is answered (HTTP 200)" [ "$s" = 200 ]
expect "tools/list serves the ten store tools, each with an input schema" json_is "$tmp/tools.json" "len(d['result']['tools']) == 10 and all('inputSchema' in t for t in d['result']['tools'])"

s="$(post "$base" "$tmp/ping.json" '{"jsonrpc":"2.0","id":31,"method":"ping"}' "${auth[@]}")"
expect "ping is answered with an empty result" json_is "$tmp/ping.json" "d.get('result') == {}"

# Messages the envelope schema refuses.
reject_case "text that is not JSON" 'not json' -32700
reject_case "a message without jsonrpc" '{"id":3,"method":"ping"}' -32602
reject_case "jsonrpc 1.0" '{"jsonrpc":"1.0","id":4,"method":"ping"}' -32602
reject_case "a null id" '{"jsonrpc":"2.0","id":null,"method":"ping"}' -32602
reject_case "a method that is not a string" '{"jsonrpc":"2.0","id":5,"method":7}' -32602
reject_case "a JSON-RPC batch" '[{"jsonrpc":"2.0","id":6,"method":"ping"}]' -32602
reject_case "initialize without protocolVersion" '{"jsonrpc":"2.0","id":7,"method":"initialize","params":{"capabilities":{}}}' -32602
reject_case "tools/call without a name" '{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"arguments":{}}}' -32602
reject_case "tools/call with arguments as a list" '{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"store_list_nodes","arguments":[]}}' -32602
reject_case "an unknown method" '{"jsonrpc":"2.0","id":10,"method":"tools/delete"}' -32601

# Tool arguments the tool's Valibot schema refuses.
reject_case "a store with no kind" "$(call 11 store_list_nodes "{\"store\":{\"dir\":\"$store_dir\"}}")" -32602
reject_case "a store of an unknown kind" "$(call 12 store_list_nodes "{\"store\":{\"kind\":\"sqlite\",\"dir\":\"$store_dir\"}}")" -32602
reject_case "an itsaplan store (not served before S-006)" "$(call 13 store_list_nodes '{"store":{"kind":"itsaplan","project":"p","base":"https://example.invalid"}}')" -32602
reject_case "a files store with no dir" "$(call 14 store_list_nodes '{"store":{"kind":"files"}}')" -32602
reject_case "a read with no id" "$(call 15 store_read_node "{\"store\":$store}")" -32602
reject_case "a read whose id is a number" "$(call 16 store_read_node "{\"store\":$store,\"id\":3}")" -32602
reject_case "a note with no body" "$(call 17 store_append_note "{\"store\":$store,\"nodeId\":\"3\"}")" -32602
reject_case "a note whose body is a number" "$(call 18 store_append_note "{\"store\":$store,\"nodeId\":\"3\",\"body\":5}")" -32602
reject_case "a document write whose version is text" "$(call 19 store_write_document "{\"store\":$store,\"id\":\"d1\",\"text\":\"x\",\"version\":\"1\"}")" -32602

# The refused writes ran nothing: the store still holds only the seeded note.
s="$(post "$base" "$tmp/count.json" "$list_notes" "${auth[@]}")"
expect "after the refused writes the store holds only the seeded note" notes_are "$tmp/count.json" 1

# A valid call still runs, and a valid write is read back.
s="$(post "$base" "$tmp/ok-read.json" "$(call 20 store_list_nodes "{\"store\":$store}")" "${auth[@]}")"
expect "a valid read runs (a result, not an error)" json_is "$tmp/ok-read.json" "'result' in d and not d['result'].get('isError')"

s="$(post "$base" "$tmp/ok-write.json" "$(call 21 store_append_note "{\"store\":$store,\"nodeId\":\"3\",\"body\":\"**F9.1** a valid append\"}")" "${auth[@]}")"
expect "a valid write runs (a result, not an error)" json_is "$tmp/ok-write.json" "'result' in d and not d['result'].get('isError')"
s="$(post "$base" "$tmp/count2.json" "$list_notes" "${auth[@]}")"
expect "the valid write is read back (two notes)" notes_are "$tmp/count2.json" 2

if [ "$fails" -ne 0 ]; then
  echo "store daemon argument validation: $fails check(s) failed"
  exit 1
fi
echo "store daemon argument validation: every check passed"
