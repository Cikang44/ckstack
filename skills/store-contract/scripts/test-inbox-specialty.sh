#!/usr/bin/env bash
# FR-114 (specialty check): the daemon refuses a route whose specialty has no profile in store-contract/profiles, and writes
# no routing note for it. A route whose specialty has a profile starts. The check runs in the daemon, so every caller is covered.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
daemon="$here/skills/store-contract/scripts/store-daemon.ts"
tmp="$(tmpdir)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT
fails=0
expect() { if "${@:2}"; then echo "ok:   $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }
json_is() { python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); sys.exit(0 if eval(sys.argv[2]) else 1)' "$1" "$2" 2>/dev/null; }
refused_call() { json_is "$1" "'result' in d and d['result'].get('isError') is True"; }
body_is() { json_is "$1" "(lambda v: $2)(json.loads(d['result']['content'][0]['text']))"; }
start() {
  CKSTACK_DAEMON_HOME="$1" bun "$daemon" >"$2" 2>&1 &
  DPID=$!
  for _ in $(seq 200); do grep -q "listening on" "$2" && return 0; kill -0 "$DPID" 2>/dev/null || return 1; sleep 0.1; done
  return 1
}
port_of() { sed -n 's/.*listening on [0-9.]*:\([0-9]*\).*/\1/p' "$1"; }
n=0
rpc() {
  n=$((n + 1)); reply="$tmp/reply$n.json"
  local body; body="$(printf '{"jsonrpc":"2.0","id":%s,"method":"tools/call","params":{"name":"%s","arguments":%s}}' "$n" "$1" "$2")"
  curl -s --max-time 15 -o "$reply" -X POST -H "Authorization: Bearer $token" -H "Content-Type: application/json" --data-binary "$body" "http://127.0.0.1:$port/mcp"
}

store_dir="$tmp/store"
echo '{"nodes":[{"id":"P1","title":"[TASK] profile fixture","parent":null,"labels":[],"body":""}]}' > "$tmp/seed.json"
bun "$here/skills/store-contract/scripts/study-store.ts" --seed "$store_dir" "$tmp/seed.json" >/dev/null 2>&1 || { echo "FAIL: could not seed the fixture store"; exit 1; }
store="{\"kind\":\"files\",\"dir\":\"$store_dir\"}"
home="$tmp/home"; mkdir -p "$home"; echo '{"port": 0}' > "$home/config.json"
start "$home" "$tmp/d1.log" || { echo "FAIL: the daemon did not start on port 0"; exit 1; }
port="$(port_of "$tmp/d1.log")"; token="$(cat "$home/token")"

rpc inbox_route "{\"store\":$store,\"taskId\":\"P1\",\"leadId\":\"lead-p\",\"workerId\":\"w-x\",\"specialty\":\"no-such-role\"}"
expect "a specialty with no profile is refused" refused_call "$reply"
rpc store_list_notes "{\"store\":$store,\"nodeId\":\"P1\"}"
expect "the refused route writes no routing note" body_is "$reply" "len(v['notes']) == 0"
rpc inbox_route "{\"store\":$store,\"taskId\":\"P1\",\"leadId\":\"lead-p\",\"workerId\":\"w-q\",\"specialty\":\"qa\"}"
expect "a specialty with a profile starts" body_is "$reply" "v == {'started': True, 'queued': False}"

[ "$fails" -eq 0 ] && { echo "inbox specialty check passed"; exit 0; }
echo "FAIL: $fails check(s) failed"
exit 1
