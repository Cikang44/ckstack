#!/usr/bin/env bash
# FR-109 (S-004): the store daemon takes a request only from this owner's loopback caller, with the owner's bearer
# token, a Host of 127.0.0.1 or localhost, and no Origin header. A refused request runs nothing. The daemon also pins
# the protocol version, refuses a tool with no access entry, answers GET with 405, issues no session id, and exits
# naming the port when the port is in use. Everything runs on a temporary CKSTACK_DAEMON_HOME with port 0. The
# non-loopback case starts a second daemon bound to this machine's own non-loopback address (--test-bind) and calls it
# from that address, so the peer rule is the check that refuses.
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
no_session() { # no_session <headers>: the reply carried headers and no Mcp-Session-Id
  [ -s "$1" ] && ! grep -qi '^mcp-session-id:' "$1"
}
no_listen() { # no_listen <log>: the log exists and never says the daemon is listening
  [ -s "$1" ] && ! grep -q "listening on" "$1"
}
exits_nonzero() { # exits_nonzero <status>: a non-zero exit that is not the timeout's 124
  [ "$1" -ne 0 ] && [ "$1" -ne 124 ]
}
start_daemon() { # start_daemon <home> <log> [args...]: starts the daemon and waits until it listens or exits
  local home="$1" log="$2"; shift 2
  CKSTACK_DAEMON_HOME="$home" bun "$daemon" "$@" >"$log" 2>&1 &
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
refused() { # refused <label> <status> <url> [curl args...]: a write from that caller is refused and runs nothing
  local label="$1" want="$2" url="$3"; shift 3
  local s
  s="$(post "$url" "$tmp/refused.json" "$write" "$@")"
  expect "$label: refused with HTTP $want" [ "$s" = "$want" ]
  expect "$label: a JSON-RPC error with code -32001 and no result" json_is "$tmp/refused.json" "d['error']['code'] == -32001 and 'result' not in d"
}

# A seeded files store: one study, a ledger node, and one note.
store_dir="$tmp/store"
printf '%s\n' '{"nodes":[{"id":"1","title":"[STUDY] access fixture","parent":null,"labels":[],"body":""},{"id":"3","title":"[LEDGER] Facts","parent":"1","labels":["ledger"],"body":""}],"notes":[{"nodeId":"3","id":"3-1","body":"**F1.1** seeded","replyTo":null}],"documents":[]}' > "$tmp/seed.json"
if ! bun "$here/skills/store-contract/scripts/study-store.ts" --seed "$store_dir" "$tmp/seed.json" >/dev/null 2>&1; then
  echo "FAIL: could not seed the fixture store"; exit 1
fi
store="{\"kind\":\"files\",\"dir\":\"$store_dir\"}"

init='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"test","version":"0"}}}'
ping='{"jsonrpc":"2.0","id":2,"method":"ping"}'
notify='{"jsonrpc":"2.0","method":"notifications/initialized"}'
list_notes="{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{\"name\":\"store_list_notes\",\"arguments\":{\"store\":$store,\"nodeId\":\"3\"}}}"
write="{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"tools/call\",\"params\":{\"name\":\"store_append_note\",\"arguments\":{\"store\":$store,\"nodeId\":\"3\",\"body\":\"**F9.9** refused write\"}}}"
unknown="{\"jsonrpc\":\"2.0\",\"id\":5,\"method\":\"tools/call\",\"params\":{\"name\":\"store_drop_everything\",\"arguments\":{\"store\":$store}}}"
ct=(-H "Content-Type: application/json")

# Daemon 1: loopback, port 0. config.json says 0, so the daemon picks a port and writes it back. Never the default port.
home="$tmp/home"
mkdir -p "$home"
printf '{"port": 0}\n' > "$home/config.json"
if ! start_daemon "$home" "$tmp/d1.log"; then
  echo "FAIL: the daemon did not start on port 0"; cat "$tmp/d1.log" 2>/dev/null; exit 1
fi
port="$(sed -n 's/.*listening on [0-9.]*:\([0-9]*\).*/\1/p' "$tmp/d1.log" | head -n 1)"
base="http://127.0.0.1:$port/mcp"
auth=(-H "Authorization: Bearer $(cat "$home/token" 2>/dev/null)" "${ct[@]}")

expect "the token file is mode 600" [ "$(stat -c %a "$home/token" 2>/dev/null)" = 600 ]
expect "port 0 is written back to config.json" json_is "$home/config.json" "d['port'] == $port"

s="$(post "$base" "$tmp/init.json" "$init" "${auth[@]}" -D "$tmp/init.headers")"
expect "a loopback call with the token is answered (HTTP 200)" [ "$s" = 200 ]
expect "initialize answers protocol 2025-03-26" json_is "$tmp/init.json" "d['result']['protocolVersion'] == '2025-03-26'"
expect "no Mcp-Session-Id is issued" no_session "$tmp/init.headers"

s="$(post "http://localhost:$port/mcp" "$tmp/localhost.json" "$ping" "${auth[@]}")"
expect "Host localhost:<port> is accepted (HTTP 200)" [ "$s" = 200 ]

s="$(post "$base" "$tmp/notify.out" "$notify" "${auth[@]}")"
expect "a notification gets HTTP 202" [ "$s" = 202 ]
expect "a notification gets no body" [ -e "$tmp/notify.out" ] && [ ! -s "$tmp/notify.out" ]

s="$(post "$base" "$tmp/pv-bad.json" "$ping" "${auth[@]}" -H "MCP-Protocol-Version: 1999-01-01")"
expect "an unsupported MCP-Protocol-Version is refused (HTTP 400)" [ "$s" = 400 ]
expect "...with JSON-RPC error -32600 and no result" json_is "$tmp/pv-bad.json" "d['error']['code'] == -32600 and 'result' not in d"
s="$(post "$base" "$tmp/pv-ok.json" "$ping" "${auth[@]}" -H "MCP-Protocol-Version: 2025-03-26")"
expect "the supported MCP-Protocol-Version is accepted (HTTP 200)" [ "$s" = 200 ]

s="$(curl -sS --max-time 15 -o "$tmp/get.json" -w '%{http_code}' "${auth[@]}" "$base" 2>/dev/null)"
expect "GET /mcp gets HTTP 405" [ "$s" = 405 ]

refused "no token" 401 "$base" "${ct[@]}"
refused "wrong token" 401 "$base" "${ct[@]}" -H "Authorization: Bearer not-the-owner-token"
refused "Host evil.example" 403 "$base" "${auth[@]}" -H "Host: evil.example:$port"
refused "Host without a port" 403 "$base" "${auth[@]}" -H "Host: 127.0.0.1"
refused "an Origin header" 403 "$base" "${auth[@]}" -H "Origin: http://evil.example"

s="$(post "$base" "$tmp/list.json" "$list_notes" "${auth[@]}")"
expect "after the refused writes the store holds only the seeded note" json_is "$tmp/list.json" "len(json.loads(d['result']['content'][0]['text'])['notes']) == 1"

s="$(post "$base" "$tmp/unknown.json" "$unknown" "${auth[@]}")"
expect "a tool with no access entry is refused with a JSON-RPC error" json_is "$tmp/unknown.json" "'error' in d and 'result' not in d"

# A caller from a non-loopback address. Daemon 2 is bound to this machine's own non-loopback IPv4 address, and the
# caller uses that address with a good token and Host, so the peer rule is the only check that can refuse.
lan="$(hostname -I 2>/dev/null | tr ' ' '\n' | grep -E '^[0-9]+(\.[0-9]+){3}$' | grep -v '^127\.' | head -n 1)"
if [ -z "$lan" ]; then
  echo "FAIL: no non-loopback IPv4 address on this machine, so the peer rule cannot be exercised"
  fails=$((fails + 1))
else
  home2="$tmp/home2"
  mkdir -p "$home2"
  printf '{"port": 0}\n' > "$home2/config.json"
  if start_daemon "$home2" "$tmp/d2.log" --test-bind "$lan"; then
    port2="$(sed -n 's/.*listening on [0-9.]*:\([0-9]*\).*/\1/p' "$tmp/d2.log" | head -n 1)"
    auth2=(-H "Authorization: Bearer $(cat "$home2/token" 2>/dev/null)" "${ct[@]}" -H "Host: 127.0.0.1:$port2")
    s="$(post "http://$lan:$port2/mcp" "$tmp/peer.json" "$ping" "${auth2[@]}")"
    expect "a caller from a non-loopback address is refused (HTTP 403)" [ "$s" = 403 ]
    expect "...with a JSON-RPC error that names loopback" json_is "$tmp/peer.json" "d['error']['code'] == -32001 and 'loopback' in d['error']['message']"
    s="$(post "http://$lan:$port2/mcp" "$tmp/peer-write.json" "$write" "${auth2[@]}")"
    expect "a write from that caller is refused (HTTP 403)" [ "$s" = 403 ]
    s="$(post "$base" "$tmp/list2.json" "$list_notes" "${auth[@]}")"
    expect "the refused peer write left no note" json_is "$tmp/list2.json" "len(json.loads(d['result']['content'][0]['text'])['notes']) == 1"
  else
    echo "FAIL: the daemon did not start with --test-bind $lan"; cat "$tmp/d2.log" 2>/dev/null
    fails=$((fails + 1))
  fi
fi

# A port in use. Daemon 3 is told to use daemon 1's port. It must exit naming that port, and must not pick another.
home3="$tmp/home3"
mkdir -p "$home3"
printf '{"port": %s}\n' "$port" > "$home3/config.json"
CKSTACK_DAEMON_HOME="$home3" timeout 20 bun "$daemon" >"$tmp/d3.log" 2>&1
code=$?
expect "a daemon whose port is in use exits with a non-zero status" exits_nonzero "$code"
expect "it names the port that is in use" grep -q "port $port is in use" "$tmp/d3.log"
expect "it does not pick another port" no_listen "$tmp/d3.log"

if [ "$fails" -ne 0 ]; then
  echo "store daemon access: $fails check(s) failed"
  exit 1
fi
echo "store daemon access: every check passed"
