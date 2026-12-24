#!/usr/bin/env bash
# FR-114 (S-008; T-009): a lead routes each task to a named worker and waits for the return. Each worker's inbox_tasks lists only
# its own tasks. The lead's inbox_wait ends once every routed task has a return, and on timeout returns the pending tasks, each
# with its latest hold reason, and next. A held return does not end the wait. inbox_list pages the lead's returns, 100 to a page,
# and shows each reply's replyTo. The inbox.ts command line (tasks, list, wait) calls the same tools through the daemon.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
daemon="$here/skills/store-contract/scripts/store-daemon.ts"
inboxts="$here/skills/store-contract/scripts/inbox.ts"
tmp="$(tmpdir)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT
fails=0
expect() { if "${@:2}"; then echo "ok:   $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }
json_is() { python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); sys.exit(0 if eval(sys.argv[2]) else 1)' "$1" "$2" 2>/dev/null; }
ok_call() { json_is "$1" "'result' in d and not d['result'].get('isError')"; }
refused_call() { json_is "$1" "'result' in d and d['result'].get('isError') is True"; }
body_is() { json_is "$1" "(lambda v: $2)(json.loads(d['result']['content'][0]['text']))"; } # body_is <reply> <expr on v, the tool's JSON value>
count_is() { [ "$(ls -A "$1" | wc -l)" = "$2" ]; } # count_is <folder> <n>: the folder holds n entries, and no temporary file
between() { [ "$1" -ge "$2" ] && [ "$1" -lt "$3" ]; } # between <n> <low> <high>: low <= n < high
hash() { printf '%s' "$1" | sha256sum | cut -c1-12; }
now_ms() { echo $(( $(date +%s%N) / 1000000 )); }
refused_cli() { ! CKSTACK_DAEMON_HOME="$home" bun "$inboxts" "$@" >/dev/null 2>&1; } # refused_cli <args>: the command line exits non-zero
start() { # start <home> <log>: starts the daemon on the home, and waits until it listens or exits; its pid is DPID
  CKSTACK_DAEMON_HOME="$1" bun "$daemon" >"$2" 2>&1 &
  DPID=$!
  for _ in $(seq 200); do grep -q "listening on" "$2" && return 0; kill -0 "$DPID" 2>/dev/null || return 1; sleep 0.1; done
  return 1
}
port_of() { sed -n 's/.*listening on [0-9.]*:\([0-9]*\).*/\1/p' "$1"; }
n=0
call() { # call <reply file> <tool> <arguments JSON>: one tools/call to the daemon, its reply in the file (safe to run in the background)
  local body; body="$(printf '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"%s","arguments":%s}}' "$2" "$3")"
  curl -s --max-time 60 -o "$1" -X POST -H "Authorization: Bearer $token" -H "Content-Type: application/json" --data-binary "$body" "http://127.0.0.1:$port/mcp"
}
rpc() { n=$((n + 1)); reply="$tmp/reply$n.json"; call "$reply" "$1" "$2"; } # rpc <tool> <arguments JSON>: its reply is in $reply
ret() { # ret <worker> <task> <taskState> <text> [reason]: a worker's return, through inbox_return
  local why=""; [ -n "${5:-}" ] && why="\"reason\":\"$5\","
  rpc inbox_return "{\"store\":$store,\"workerId\":\"$1\",\"taskId\":\"$2\",\"taskState\":\"$3\",$why\"text\":\"$4\"}"
}

# The fixture: T1 and T2 are routed to lead-a's two workers in the test, and T3 to lead-b's worker.
store_dir="$tmp/store"
echo '{"nodes":[{"id":"T1","title":"[TASK] route fixture one","parent":null,"labels":[],"body":""},{"id":"T2","title":"[TASK] route fixture two","parent":null,"labels":[],"body":""},{"id":"T3","title":"[TASK] lead-b fixture","parent":null,"labels":[],"body":""}]}' > "$tmp/seed.json"
bun "$here/skills/store-contract/scripts/study-store.ts" --seed "$store_dir" "$tmp/seed.json" >/dev/null 2>&1 || { echo "FAIL: could not seed the fixture store"; exit 1; }
store="{\"kind\":\"files\",\"dir\":\"$store_dir\"}"

# The daemon: a temporary home and port 0, so it picks a free port and writes it back.
home="$tmp/home"; mkdir -p "$home"; echo '{"port": 0}' > "$home/config.json"
start "$home" "$tmp/d1.log" || { echo "FAIL: the daemon did not start on port 0"; cat "$tmp/d1.log"; exit 1; }
port="$(port_of "$tmp/d1.log")"; token="$(cat "$home/token")"
inbox="$home/inbox/lead-a"
text_held="Paused at the usage limit."
text_busy="Paused again: the server is busy."
text_done="Slice done; the tests pass."
text_docs="Slice done; the docs are updated."
text_docs2="Slice done; the docs are updated, and one link is fixed."
t1_done="T1--done--$(hash "$text_done").md"
t2_done="T2--done--$(hash "$text_docs").md"

# (1) Routing, and each worker's own list: a worker receives only its own task.
rpc inbox_route "{\"store\":$store,\"taskId\":\"T1\",\"leadId\":\"lead-a\",\"workerId\":\"worker-a\",\"specialty\":\"qa\"}"
expect "lead-a routes T1 to worker-a, under the specialty qa" ok_call "$reply"
rpc inbox_route "{\"store\":$store,\"taskId\":\"T2\",\"leadId\":\"lead-a\",\"workerId\":\"worker-b\",\"specialty\":\"engineer\"}"
expect "lead-a routes T2 to worker-b, under the specialty engineer" ok_call "$reply"
rpc inbox_route "{\"store\":$store,\"taskId\":\"T3\",\"leadId\":\"lead-b\",\"workerId\":\"worker-c\",\"specialty\":\"qa\"}"
expect "lead-b routes T3 to worker-c" ok_call "$reply"
rpc inbox_tasks "{\"store\":$store,\"workerId\":\"worker-a\"}"
expect "worker-a's inbox_tasks lists only T1, with its lead and state running" body_is "$reply" "[(t['taskId'], t['leadId'], t['state']) for t in v] == [('T1', 'lead-a', 'running')]"
rpc inbox_tasks "{\"store\":$store,\"workerId\":\"worker-b\"}"
expect "worker-b's inbox_tasks lists only T2" body_is "$reply" "[t['taskId'] for t in v] == ['T2']"
rpc inbox_tasks "{\"store\":$store,\"workerId\":\"worker-c\"}"
expect "worker-c's inbox_tasks lists only T3, the task of lead-b" body_is "$reply" "[t['taskId'] for t in v] == ['T3']"
rpc inbox_tasks "{\"store\":$store,\"workerId\":\"worker-z\"}"
expect "a worker with no routed task gets an empty list" body_is "$reply" "v == []"

# (2) A wait with nothing returned ends on its timeout, with next. The 10.5 s is longer than the daemon's default idle timeout
# of 10 s, so a reply that waits that long is not cut short.
t0="$(now_ms)"
rpc inbox_wait "{\"store\":$store,\"leadId\":\"lead-a\",\"timeoutMs\":10500}"
waited=$(( $(now_ms) - t0 ))
expect "with no return, the wait ends on its timeout: T1 and T2 pending with no hold, and next says call again" body_is "$reply" "v['done'] is False and v['returned'] == [] and sorted((p['taskId'], p['hold']) for p in v['pending']) == [('T1', None), ('T2', None)] and v['next'] == 'call inbox_wait again'"
expect "the wait ran for its full 10.5 s" between "$waited" 10500 60000

# (3) A held return does not end the wait. A hold is recorded, then a second hold for T1 lands while the wait runs: the task
# stays pending at the timeout, and the wait reports the latest hold reason.
ret worker-a T1 held "$text_held" usage-limit
expect "worker-a returns T1 held, with the reason usage-limit" ok_call "$reply"
t0="$(now_ms)"
call "$tmp/held-wait.json" inbox_wait "{\"store\":$store,\"leadId\":\"lead-a\",\"taskIds\":[\"T1\"],\"timeoutMs\":2500}" &
bg=$!
sleep 1
ret worker-a T1 held "$text_busy" server-busy
expect "a second hold for T1 lands while the wait runs" ok_call "$reply"
wait "$bg"
waited=$(( $(now_ms) - t0 ))
expect "the held return did not end the wait: T1 is pending with its latest hold reason, server-busy" body_is "$tmp/held-wait.json" "v['done'] is False and v['returned'] == [] and [(p['taskId'], p['hold']) for p in v['pending']] == [('T1', 'server-busy')]"
expect "the wait ran past the held return at 1 s, to its 2.5 s timeout" between "$waited" 2400 60000

# (4) Both returns come in while the wait runs: it ends on the second, with both returned and none pending.
t0="$(now_ms)"
call "$tmp/both-wait.json" inbox_wait "{\"store\":$store,\"leadId\":\"lead-a\",\"timeoutMs\":8000}" &
bg=$!
sleep 0.5
ret worker-a T1 done "$text_done"
expect "worker-a returns T1 done" ok_call "$reply"
sleep 1
ret worker-b T2 done "$text_docs"
expect "worker-b returns T2 done" ok_call "$reply"
wait "$bg"
waited=$(( $(now_ms) - t0 ))
expect "the wait ends once both returns are in: T1 and T2 returned, none pending, next empty" body_is "$tmp/both-wait.json" "v['done'] is True and sorted(r['taskId'] for r in v['returned']) == ['T1', 'T2'] and v['pending'] == [] and v['next'] is None"
expect "and it ends at the second return, about 1.5 s in, not at its 8 s timeout" between "$waited" 1400 6000

# (5) inbox_list: the lead's returns, 100 to a page. A reply shows the first return it corrects, in replyTo.
ret worker-b T2 done "$text_docs2"
expect "a different text for T2's done return is recorded as a reply to it" body_is "$reply" "v['replyTo'] == '$t2_done'"
for i in $(seq 1 100); do ret worker-a T1 done "Reply $i to the first return."; done
expect "105 returns are in the lead's inbox, and no temporary file is left" count_is "$inbox" 105
rpc inbox_list "{\"store\":$store,\"leadId\":\"lead-a\"}"
page1="$reply"
expect "the first page holds 100 returns, with a cursor" body_is "$page1" "len(v['returns']) == 100 and v['nextCursor'] is not None and sum(1 for e in v['returns'] if e['replyTo'] == '$t1_done') >= 99"
cursor="$(python3 -I -c 'import json, sys; print(json.loads(json.load(open(sys.argv[1]))["result"]["content"][0]["text"])["nextCursor"])' "$page1")"
rpc inbox_list "{\"store\":$store,\"leadId\":\"lead-a\",\"cursor\":\"$cursor\"}"
expect "the second page holds the other 5 returns, and no cursor" body_is "$reply" "len(v['returns']) == 5 and v['nextCursor'] is None"
expect "T2's two returns: the reply shows replyTo the first, and the first shows none" body_is "$reply" "sorted(map(str, [e['replyTo'] for e in v['returns'] if e['taskId'] == 'T2'])) == ['None', '$t2_done']"

# (6) Refusals and the cap: a wait for a task routed to another lead, or to no task in the store, is refused. A timeoutMs above
# 45 s is capped, not refused: T1 and T2 are both returned, so this wait ends at once.
rpc inbox_wait "{\"store\":$store,\"leadId\":\"lead-a\",\"taskIds\":[\"T3\"],\"timeoutMs\":500}"
expect "a wait for T3, which lead-b routed, is refused" refused_call "$reply"
rpc inbox_wait "{\"store\":$store,\"leadId\":\"lead-a\",\"taskIds\":[\"T9\"]}"
expect "a wait for a task that is not in the store is refused" refused_call "$reply"
rpc inbox_wait "{\"store\":$store,\"leadId\":\"lead-a\",\"taskIds\":[\"T1\",\"T2\"],\"timeoutMs\":60000}"
expect "a timeoutMs above 45000 is accepted, and both returned tasks end the wait at once" body_is "$reply" "v['done'] is True"
rpc inbox_list "{\"store\":$store,\"leadId\":\"bad name!\"}"
expect "a lead name with a space is refused by its schema (-32602)" json_is "$reply" "d.get('error', {}).get('code') == -32602"

# (7) The inbox.ts command line: tasks, list and wait call the same tools, with the daemon's token and the declared names.
CKSTACK_DAEMON_HOME="$home" bun "$inboxts" tasks --worker worker-b --store-dir "$store_dir" > "$tmp/cli-tasks.json" 2>/dev/null
expect "inbox.ts tasks lists worker-b's T2" json_is "$tmp/cli-tasks.json" "[t['taskId'] for t in d] == ['T2']"
CKSTACK_DAEMON_HOME="$home" bun "$inboxts" wait --lead lead-a --tasks T1,T2 --timeout-ms 500 --store-dir "$store_dir" > "$tmp/cli-wait.json" 2>/dev/null
expect "inbox.ts wait ends at once when T1 and T2 are returned" json_is "$tmp/cli-wait.json" "d['done'] is True"
CKSTACK_DAEMON_HOME="$home" bun "$inboxts" list --lead lead-a --store-dir "$store_dir" > "$tmp/cli-list.json" 2>/dev/null
expect "inbox.ts list prints the first page of 100 returns" json_is "$tmp/cli-list.json" "len(d['returns']) == 100"
expect "inbox.ts with no store is refused, with a non-zero exit" refused_cli tasks --worker worker-b

[ "$fails" -eq 0 ] && { echo "inbox route oracle passed"; exit 0; }
echo "FAIL: $fails check(s) failed"
exit 1
