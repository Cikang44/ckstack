#!/usr/bin/env bash
# FR-114 (S-012; T-013): a lead routes each task with inbox_route. A route with a free slot returns started, and the lead
# starts the worker; a route above the lead's limit returns queued. When a return frees a slot, inbox_promote starts the
# oldest queued task, and the lead starts its worker. The inbox reference (references/inbox.md) names the three calls, and
# each specialty has a profile that names it. The rest of the procedure is checked by review.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
daemon="$here/skills/store-contract/scripts/store-daemon.ts"
skill="$here/skills/store-contract"
tmp="$(tmpdir)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT
fails=0
expect() { if "${@:2}"; then echo "ok:   $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }
json_is() { python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); sys.exit(0 if eval(sys.argv[2]) else 1)' "$1" "$2" 2>/dev/null; }
ok_call() { json_is "$1" "'result' in d and not d['result'].get('isError')"; }
body_is() { json_is "$1" "(lambda v: $2)(json.loads(d['result']['content'][0]['text']))"; } # body_is <reply> <expr on v, the tool's JSON value>
profile_names() { grep -q "^# Profile: $1\$" "$skill/profiles/$1.md" 2>/dev/null; } # profile_names <specialty>: its profile file exists and names it
start() { # start <home> <log>: starts the daemon on the home, and waits until it listens or exits; its pid is DPID
  CKSTACK_DAEMON_HOME="$1" bun "$daemon" >"$2" 2>&1 &
  DPID=$!
  for _ in $(seq 200); do grep -q "listening on" "$2" && return 0; kill -0 "$DPID" 2>/dev/null || return 1; sleep 0.1; done
  return 1
}
port_of() { sed -n 's/.*listening on [0-9.]*:\([0-9]*\).*/\1/p' "$1"; }
n=0
rpc() { # rpc <tool> <arguments JSON>: one tools/call to the daemon; its reply is in $reply
  n=$((n + 1)); reply="$tmp/reply$n.json"
  local body; body="$(printf '{"jsonrpc":"2.0","id":%s,"method":"tools/call","params":{"name":"%s","arguments":%s}}' "$n" "$1" "$2")"
  curl -s --max-time 15 -o "$reply" -X POST -H "Authorization: Bearer $token" -H "Content-Type: application/json" --data-binary "$body" "http://127.0.0.1:$port/mcp"
}

# The fixture: three tasks, none Canceled. The lead's leadTaskLimit is 2 in the daemon's config.json.
store_dir="$tmp/store"
echo '{"nodes":[{"id":"L1","title":"[TASK] launch fixture 1","parent":null,"labels":[],"body":""},{"id":"L2","title":"[TASK] launch fixture 2","parent":null,"labels":[],"body":""},{"id":"L3","title":"[TASK] launch fixture 3","parent":null,"labels":[],"body":""}]}' > "$tmp/seed.json"
bun "$here/skills/store-contract/scripts/study-store.ts" --seed "$store_dir" "$tmp/seed.json" >/dev/null 2>&1 || { echo "FAIL: could not seed the fixture store"; exit 1; }
store="{\"kind\":\"files\",\"dir\":\"$store_dir\"}"

home="$tmp/home"; mkdir -p "$home"; echo '{"port": 0, "leadTaskLimit": 2}' > "$home/config.json"
start "$home" "$tmp/d1.log" || { echo "FAIL: the daemon did not start on port 0"; cat "$tmp/d1.log"; exit 1; }
port="$(port_of "$tmp/d1.log")"; token="$(cat "$home/token")"

# (1) A route with a free slot returns started, and the next one too. A route above the lead's limit returns queued.
rpc inbox_route "{\"store\":$store,\"taskId\":\"L1\",\"leadId\":\"lead-c\",\"workerId\":\"engineer-1\",\"specialty\":\"engineer\"}"
expect "a route with a free slot returns started" body_is "$reply" "v == {'started': True, 'queued': False}"
rpc inbox_route "{\"store\":$store,\"taskId\":\"L2\",\"leadId\":\"lead-c\",\"workerId\":\"engineer-2\",\"specialty\":\"engineer\"}"
expect "a second route with a free slot also returns started" body_is "$reply" "v == {'started': True, 'queued': False}"
rpc inbox_route "{\"store\":$store,\"taskId\":\"L3\",\"leadId\":\"lead-c\",\"workerId\":\"qa-1\",\"specialty\":\"qa\"}"
expect "a route above the lead's limit returns queued" body_is "$reply" "v == {'started': False, 'queued': True}"

# (2) With both slots full, promote starts nothing. A return frees a slot, and promote then starts the queued task L3.
rpc inbox_promote "{\"store\":$store,\"leadId\":\"lead-c\"}"
expect "with both slots full, inbox_promote starts nothing" body_is "$reply" "v is None"
rpc inbox_return "{\"store\":$store,\"workerId\":\"engineer-1\",\"taskId\":\"L1\",\"taskState\":\"done\",\"text\":\"L1 finished.\"}"
expect "engineer-1 returns L1 as done" ok_call "$reply"
rpc inbox_promote "{\"store\":$store,\"leadId\":\"lead-c\"}"
expect "after the return, inbox_promote starts the queued task L3" body_is "$reply" "v == 'L3'"
rpc store_list_notes "{\"store\":$store,\"nodeId\":\"L3\"}"
expect "L3's latest note says state=running for qa-1, so its worker is started" body_is "$reply" "v['notes'][-1]['body'] == 'routed: worker=qa-1 lead=lead-c specialty=qa state=running'"

# (3) Each specialty has a profile in skills/store-contract/profiles/, and the profile names its specialty.
expect "the engineer profile exists and names the specialty engineer" profile_names engineer
expect "the qa profile exists and names the specialty qa" profile_names qa

# (4) The inbox reference names the three calls the launch uses.
expect "the inbox reference names inbox_route" grep -q "inbox_route" "$skill/references/inbox.md"
expect "the inbox reference names inbox_promote" grep -q "inbox_promote" "$skill/references/inbox.md"
expect "the inbox reference names inbox_wait" grep -q "inbox_wait" "$skill/references/inbox.md"

[ "$fails" -eq 0 ] && { echo "inbox launch oracle passed"; exit 0; }
echo "FAIL: $fails check(s) failed"
exit 1
