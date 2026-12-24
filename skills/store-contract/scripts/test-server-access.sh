#!/usr/bin/env bash
# FR-109 (S-004): the store daemon serves a request only from this owner's loopback caller, with the owner's bearer token,
# a Host of 127.0.0.1 or localhost, and no Origin header; a refused request runs nothing. It also pins the protocol version,
# refuses a tool with no access entry, issues no session id, and exits naming the port when it is in use. The peer rule is
# tested by a second daemon on this machine's non-loopback address (--test-bind), called from there with a good token.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd)"
daemon="$here/skills/store-contract/scripts/store-daemon.ts"
tmp="$(mktemp -d)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT
fails=0
expect() { if "${@:2}"; then echo "ok:   $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }
json_is() { python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); sys.exit(0 if eval(sys.argv[2]) else 1)' "$1" "$2" 2>/dev/null; }
notes_are() { json_is "$1" "len(json.loads(d['result']['content'][0]['text'])['notes']) == $2"; }
replied() { [ "$S" = "$1" ] && json_is "$2" "$3"; } # replied <status> <file> <expr>: the last POST got that status, and its JSON holds
empty_file() { [ -e "$1" ] && [ ! -s "$1" ]; }
no_session() { ! grep -qi '^mcp-session-id:' "$1"; }
no_listen() { ! grep -q "listening on" "$1"; }
start() { # start <home> <log> [args...]: starts the daemon, and waits until it listens or exits
  CKSTACK_DAEMON_HOME="$1" bun "$daemon" "${@:3}" >"$2" 2>&1 &
  local pid=$!
  for _ in $(seq 200); do grep -q "listening on" "$2" && return 0; kill -0 "$pid" 2>/dev/null || return 1; sleep 0.1; done
  return 1
}
port_of() { sed -n 's/.*listening on [0-9.]*:\([0-9]*\).*/\1/p' "$1"; }
post() { S="$(curl -s --max-time 15 -o "$2" -w '%{http_code}' -X POST --data-binary "$3" "${@:4}" "$1")"; }
refused() { # refused <label> <status> <url> [curl args...]: the write gets that status and -32001, and runs nothing
  local label="$1" want="$2" url="$3"; shift 3
  post "$url" "$tmp/refused.json" "$write" "$@"
  expect "$label: refused with HTTP $want and JSON-RPC -32001" replied "$want" "$tmp/refused.json" "d['error']['code'] == -32001 and 'result' not in d"
}
call() { printf '{"jsonrpc":"2.0","id":%s,"method":"tools/call","params":{"name":"%s","arguments":%s}}' "$1" "$2" "$3"; }

store_dir="$tmp/store"
echo '{"nodes":[{"id":"1","title":"[STUDY] access fixture","parent":null,"labels":[],"body":""},{"id":"3","title":"[LEDGER] Facts","parent":"1","labels":["ledger"],"body":""}],"notes":[{"nodeId":"3","id":"3-1","body":"**F1.1** seeded","replyTo":null}],"documents":[]}' > "$tmp/seed.json"
bun "$here/skills/store-contract/scripts/study-store.ts" --seed "$store_dir" "$tmp/seed.json" >/dev/null 2>&1 || { echo "FAIL: could not seed the fixture store"; exit 1; }
store="{\"kind\":\"files\",\"dir\":\"$store_dir\"}"
init='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"test","version":"0"}}}'
ping='{"jsonrpc":"2.0","id":2,"method":"ping"}'
notify='{"jsonrpc":"2.0","method":"notifications/initialized"}'
list_notes="$(call 3 store_list_notes "{\"store\":$store,\"nodeId\":\"3\"}")"
write="$(call 4 store_append_note "{\"store\":$store,\"nodeId\":\"3\",\"body\":\"**F9.9** refused write\"}")"
unknown="$(call 5 store_drop_everything "{\"store\":$store}")"

# Daemon 1: loopback, port 0, so it picks a port and writes it back. Never the default port.
home="$tmp/home"; mkdir -p "$home"; echo '{"port": 0}' > "$home/config.json"
start "$home" "$tmp/d1.log" || { echo "FAIL: the daemon did not start on port 0"; cat "$tmp/d1.log"; exit 1; }
port="$(port_of "$tmp/d1.log")"
base="http://127.0.0.1:$port/mcp"
ct=(-H "Content-Type: application/json")
auth=(-H "Authorization: Bearer $(cat "$home/token")" "${ct[@]}")
expect "the token file is mode 600" [ "$(stat -c %a "$home/token")" = 600 ]
modes_600() { [ "$(stat -c %a "$1")" = 600 ] && [ "$(stat -c %a "$2")" = 600 ]; }
expect "the lead token file and the worker token file are mode 600 (FR-118)" modes_600 "$home/lead-token" "$home/worker-token"
expect "port 0 is written back to config.json" json_is "$home/config.json" "d['port'] == $port"
post "$base" "$tmp/init.json" "$init" "${auth[@]}" -D "$tmp/init.headers"
expect "a loopback call with the token is answered: initialize gives protocol 2025-03-26" json_is "$tmp/init.json" "d['result']['protocolVersion'] == '2025-03-26'"
expect "no Mcp-Session-Id is issued" no_session "$tmp/init.headers"
post "http://localhost:$port/mcp" "$tmp/localhost.json" "$ping" "${auth[@]}"
expect "Host localhost:<port> is accepted" json_is "$tmp/localhost.json" "'result' in d"
post "$base" "$tmp/notify.out" "$notify" "${auth[@]}"
expect "a notification gets HTTP 202" [ "$S" = 202 ]
expect "...and no body" empty_file "$tmp/notify.out"
post "$base" "$tmp/pv-bad.json" "$ping" "${auth[@]}" -H "MCP-Protocol-Version: 1999-01-01"
expect "an unsupported MCP-Protocol-Version is refused: HTTP 400, JSON-RPC -32600, no result" replied 400 "$tmp/pv-bad.json" "d['error']['code'] == -32600 and 'result' not in d"
post "$base" "$tmp/pv-ok.json" "$ping" "${auth[@]}" -H "MCP-Protocol-Version: 2025-03-26"
expect "the supported MCP-Protocol-Version is accepted" json_is "$tmp/pv-ok.json" "'result' in d"
S="$(curl -s -o /dev/null -w '%{http_code}' "${auth[@]}" "$base")"
expect "GET /mcp gets HTTP 405" [ "$S" = 405 ]
refused "no token" 401 "$base" "${ct[@]}"
refused "wrong token" 401 "$base" "${ct[@]}" -H "Authorization: Bearer not-the-owner-token"
refused "a token issued to no role" 401 "$base" "${ct[@]}" -H "Authorization: Bearer $(python3 -I -c 'import secrets; print(secrets.token_hex(32))')"
post "$base" "$tmp/worker-ping.json" "$ping" -H "Content-Type: application/json" -H "Authorization: Bearer $(cat "$home/worker-token")"
expect "the worker token is accepted (a ping is answered)" json_is "$tmp/worker-ping.json" "'result' in d"
refused "Host evil.example" 403 "$base" "${auth[@]}" -H "Host: evil.example:$port"
refused "Host without a port" 403 "$base" "${auth[@]}" -H "Host: 127.0.0.1"
refused "an Origin header" 403 "$base" "${auth[@]}" -H "Origin: http://evil.example"
post "$base" "$tmp/list.json" "$list_notes" "${auth[@]}"
expect "after the refused writes the store holds only the seeded note" notes_are "$tmp/list.json" 1
post "$base" "$tmp/unknown.json" "$unknown" "${auth[@]}"
expect "a tool with no access entry is refused with a JSON-RPC error" json_is "$tmp/unknown.json" "'error' in d and 'result' not in d"

# Daemon 2 is bound to this machine's non-loopback IPv4 address. The caller uses that address with a good token and Host,
# so the peer rule is the only check that can refuse.
lan="$(hostname -I | tr ' ' '\n' | grep -E '^[0-9]+(\.[0-9]+){3}$' | grep -v '^127\.' | head -n 1)"
home2="$tmp/home2"; mkdir -p "$home2"; echo '{"port": 0}' > "$home2/config.json"
if [ -n "$lan" ] && start "$home2" "$tmp/d2.log" --test-bind "$lan"; then
  auth2=(-H "Authorization: Bearer $(cat "$home2/token")" "${ct[@]}" -H "Host: 127.0.0.1:$(port_of "$tmp/d2.log")")
  post "http://$lan:$(port_of "$tmp/d2.log")/mcp" "$tmp/peer.json" "$ping" "${auth2[@]}"
  expect "a non-loopback caller is refused: HTTP 403, JSON-RPC -32001, a message that names loopback" replied 403 "$tmp/peer.json" "d['error']['code'] == -32001 and 'loopback' in d['error']['message']"
  post "http://$lan:$(port_of "$tmp/d2.log")/mcp" "$tmp/peer-write.json" "$write" "${auth2[@]}"
  expect "a write from that caller is refused with HTTP 403" [ "$S" = 403 ]
  post "$base" "$tmp/list2.json" "$list_notes" "${auth[@]}"
  expect "the refused peer write left no note" notes_are "$tmp/list2.json" 1
else
  echo "FAIL: no daemon could be bound to a non-loopback address (${lan:-none found})"; fails=$((fails + 1))
fi

# Daemon 3 is told to use daemon 1's port. It must exit naming that port, and must not pick another.
home3="$tmp/home3"; mkdir -p "$home3"; echo "{\"port\": $port}" > "$home3/config.json"
CKSTACK_DAEMON_HOME="$home3" timeout 20 bun "$daemon" >"$tmp/d3.log" 2>&1; code=$?
expect "a daemon whose port is in use exits non-zero, and not on the timeout" [ "$code" -ne 0 -a "$code" -ne 124 ]
expect "it names the port that is in use" grep -q "port $port is in use" "$tmp/d3.log"
expect "it does not pick another port" no_listen "$tmp/d3.log"

if [ "$fails" -ne 0 ]; then echo "store daemon access: $fails check(s) failed"; exit 1; fi
echo "store daemon access: every check passed"
