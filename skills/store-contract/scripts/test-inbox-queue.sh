#!/usr/bin/env bash
# FR-114 (S-007, queue): a lead runs at most leadTaskLimit tasks at once. A task routed while the lead's slots are full is
# queued, and inbox_promote starts the oldest queued task when a slot frees. A queued task's return is refused until it is
# promoted. A return, a held return or a cancel frees a slot. A task routed again after its return counts as running.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
daemon="$here/skills/store-contract/scripts/store-daemon.ts"
tmp="$(tmpdir)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT
fails=0
expect() { if "${@:2}"; then echo "ok:   $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }
json_is() { python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); sys.exit(0 if eval(sys.argv[2]) else 1)' "$1" "$2" 2>/dev/null; }
ok_call() { json_is "$1" "'result' in d and not d['result'].get('isError')"; }
refused_call() { json_is "$1" "'result' in d and d['result'].get('isError') is True"; }
body_is() { json_is "$1" "(lambda v: $2)(json.loads(d['result']['content'][0]['text']))"; } # body_is <reply> <expr on v, the tool's JSON value>
no_file_for() { ! ls "$1" 2>/dev/null | grep -q "^$2--"; } # no_file_for <folder> <taskId>: no return of that task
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

# The fixture: four tasks, none Canceled. The lead's leadTaskLimit is 2 in the daemon's config.json.
store_dir="$tmp/store"
echo '{"nodes":[{"id":"Q1","title":"[TASK] queue fixture 1","parent":null,"labels":[],"body":""},{"id":"Q2","title":"[TASK] queue fixture 2","parent":null,"labels":[],"body":""},{"id":"Q3","title":"[TASK] queue fixture 3","parent":null,"labels":[],"body":""},{"id":"Q4","title":"[TASK] queue fixture 4","parent":null,"labels":[],"body":""}]}' > "$tmp/seed.json"
bun "$here/skills/store-contract/scripts/study-store.ts" --seed "$store_dir" "$tmp/seed.json" >/dev/null 2>&1 || { echo "FAIL: could not seed the fixture store"; exit 1; }
store="{\"kind\":\"files\",\"dir\":\"$store_dir\"}"

home="$tmp/home"; mkdir -p "$home"; echo '{"port": 0, "leadTaskLimit": 2}' > "$home/config.json"
start "$home" "$tmp/d1.log" || { echo "FAIL: the daemon did not start on port 0"; cat "$tmp/d1.log"; exit 1; }
port="$(port_of "$tmp/d1.log")"; token="$(cat "$home/token")"
inbox="$home/inbox/lead-a"

expect "with no leadTaskLimit in config.json, the default is 4" [ "$(CKSTACK_DAEMON_HOME="$tmp/empty" bun -e "import('$here/skills/store-contract/scripts/inbox.ts').then((m) => console.log(m.leadTaskLimit()))" 2>/dev/null)" = 4 ]

# Two slots: Q1 and Q2 start, and Q3 is queued (FR-114).
rpc inbox_route "{\"store\":$store,\"taskId\":\"Q1\",\"leadId\":\"lead-a\",\"workerId\":\"worker-1\",\"specialty\":\"qa\"}"
expect "with a free slot, a route starts the task: started, not queued" body_is "$reply" "v == {'started': True, 'queued': False}"
rpc inbox_route "{\"store\":$store,\"taskId\":\"Q2\",\"leadId\":\"lead-a\",\"workerId\":\"worker-2\",\"specialty\":\"qa\"}"
expect "the second route also starts, as the second slot is free" body_is "$reply" "v == {'started': True, 'queued': False}"
rpc inbox_route "{\"store\":$store,\"taskId\":\"Q3\",\"leadId\":\"lead-a\",\"workerId\":\"worker-3\",\"specialty\":\"qa\"}"
expect "with both slots full, a route is queued: not started, queued" body_is "$reply" "v == {'started': False, 'queued': True}"
rpc store_list_notes "{\"store\":$store,\"nodeId\":\"Q3\"}"
expect "Q3's routing note says state=queued" body_is "$reply" "v['notes'][-1]['body'] == 'routed: worker=worker-3 lead=lead-a specialty=qa state=queued'"
rpc store_list_notes "{\"store\":$store,\"nodeId\":\"Q1\"}"
expect "Q1's routing note says state=running" body_is "$reply" "v['notes'][-1]['body'] == 'routed: worker=worker-1 lead=lead-a specialty=qa state=running'"

# Promote needs a free slot: with both full, it returns nothing (null).
rpc inbox_promote "{\"store\":$store,\"leadId\":\"lead-a\"}"
expect "inbox_promote returns nothing while both slots are full" body_is "$reply" "v is None"
rpc inbox_return "{\"store\":$store,\"workerId\":\"worker-3\",\"taskId\":\"Q3\",\"taskState\":\"done\",\"text\":\"too early\"}"
expect "a queued task's return is refused until it is promoted" refused_call "$reply"
expect "and no return of Q3 was written" no_file_for "$inbox" Q3

# A return frees a slot, and promote then starts the oldest queued task, Q3.
rpc inbox_return "{\"store\":$store,\"workerId\":\"worker-1\",\"taskId\":\"Q1\",\"taskState\":\"done\",\"text\":\"Q1 finished.\"}"
expect "worker-1 returns Q1 as done" ok_call "$reply"
rpc inbox_promote "{\"store\":$store,\"leadId\":\"lead-a\"}"
expect "after Q1's return, inbox_promote starts the queued task Q3" body_is "$reply" "v == 'Q3'"
rpc store_list_notes "{\"store\":$store,\"nodeId\":\"Q3\"}"
expect "Q3's latest note now says state=running" body_is "$reply" "v['notes'][-1]['body'] == 'routed: worker=worker-3 lead=lead-a specialty=qa state=running'"
rpc inbox_promote "{\"store\":$store,\"leadId\":\"lead-a\"}"
expect "with Q2 and Q3 running, promote returns nothing" body_is "$reply" "v is None"

# A held return frees a slot too. Q1 is then routed again while a slot is free, so it runs; a fourth route is queued.
rpc inbox_return "{\"store\":$store,\"workerId\":\"worker-2\",\"taskId\":\"Q2\",\"taskState\":\"held\",\"reason\":\"usage-limit\",\"text\":\"Paused.\"}"
expect "worker-2 returns Q2 as held, which frees a slot" ok_call "$reply"
rpc inbox_route "{\"store\":$store,\"taskId\":\"Q1\",\"leadId\":\"lead-a\",\"workerId\":\"worker-1\",\"specialty\":\"qa\"}"
expect "Q1, routed again after its return, starts while one slot is free" body_is "$reply" "v == {'started': True, 'queued': False}"
rpc inbox_route "{\"store\":$store,\"taskId\":\"Q4\",\"leadId\":\"lead-a\",\"workerId\":\"worker-4\",\"specialty\":\"qa\"}"
expect "with Q3 and Q1 running, a fourth route is queued" body_is "$reply" "v == {'started': False, 'queued': True}"

[ "$fails" -eq 0 ] && { echo "inbox queue oracle passed"; exit 0; }
echo "FAIL: $fails check(s) failed"
exit 1
