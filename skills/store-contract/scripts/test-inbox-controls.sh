#!/usr/bin/env bash
# FR-117 (S-013; T-014): a lead cancels a routed task, reassigns it by routing it again, and sets a due date on it. A cancelled
# task is listed to no worker, by inbox_tasks or by the default inbox_wait; a return for it and a route to it are refused, with a
# message that says it is cancelled; and the cancel frees the lead's slot. A reassigned task is listed by the second worker, and a
# return from the first is refused. A due date that has passed makes the task's pending entry overdue: true; a future one does not.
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
refused_call() { json_is "$1" "'error' in d or d.get('result', {}).get('isError') is True"; }
says_cancelled() { grep -q cancelled "$1"; }
body_is() { json_is "$1" "(lambda v: $2)(json.loads(d['result']['content'][0]['text']))"; } # body_is <reply> <expr on v, the tool's JSON value>
start() { # start <home> <log>: starts the daemon on the home, and waits until it listens or exits
  CKSTACK_DAEMON_HOME="$1" bun "$daemon" >"$2" 2>&1 &
  local pid=$!
  for _ in $(seq 200); do grep -q "listening on" "$2" && return 0; kill -0 "$pid" 2>/dev/null || return 1; sleep 0.1; done
  return 1
}
n=0
call() { # call <reply file> <tool> <arguments JSON>: one tools/call to the daemon, its reply in the file
  local body; body="$(printf '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"%s","arguments":%s}}' "$2" "$3")"
  curl -s --max-time 60 -o "$1" -X POST -H "Authorization: Bearer $token" -H "Content-Type: application/json" --data-binary "$body" "http://127.0.0.1:$port/mcp"
}
rpc() { n=$((n + 1)); reply="$tmp/reply$n.json"; call "$reply" "$1" "$2"; } # rpc <tool> <arguments JSON>: its reply is in $reply
route() { rpc inbox_route "{\"store\":$store,\"taskId\":\"$1\",\"leadId\":\"$2\",\"workerId\":\"$3\",\"specialty\":\"qa\"}"; } # route <task> <lead> <worker>

# The fixture: nine tasks, each routed in the test. Their notes are written by the daemon, never seeded.
store_dir="$tmp/store"
nodes=""
for id in T1 T2 R1 D1 D2 T5 T6 T7 T8 T9; do nodes="$nodes${nodes:+,}{\"id\":\"$id\",\"title\":\"[TASK] controls fixture $id\",\"parent\":null,\"labels\":[],\"body\":\"\"}"; done
echo "{\"nodes\":[$nodes]}" > "$tmp/seed.json"
bun "$here/skills/store-contract/scripts/study-store.ts" --seed "$store_dir" "$tmp/seed.json" >/dev/null 2>&1 || { echo "FAIL: could not seed the fixture store"; exit 1; }
store="{\"kind\":\"files\",\"dir\":\"$store_dir\"}"

# The daemon: a temporary home and port 0, so it picks a free port and writes it back.
home="$tmp/home"; mkdir -p "$home"; echo '{"port": 0}' > "$home/config.json"
start "$home" "$tmp/d1.log" || { echo "FAIL: the daemon did not start on port 0"; cat "$tmp/d1.log"; exit 1; }
port="$(sed -n 's/.*listening on [0-9.]*:\([0-9]*\).*/\1/p' "$tmp/d1.log")"; token="$(cat "$home/token")"

# (1) Cancel: lead-a routes T1 to worker-a and T2 to worker-b, then cancels T1. Only the owning lead cancels.
route T1 lead-a worker-a; expect "lead-a routes T1 to worker-a" ok_call "$reply"
route T2 lead-a worker-b; expect "lead-a routes T2 to worker-b" ok_call "$reply"
rpc inbox_cancel "{\"store\":$store,\"taskId\":\"T1\",\"leadId\":\"lead-a\"}"
expect "lead-a cancels its routed task T1" ok_call "$reply"
rpc inbox_cancel "{\"store\":$store,\"taskId\":\"T2\",\"leadId\":\"lead-b\"}"
expect "lead-b cannot cancel T2, which lead-a owns" refused_call "$reply"
lead_token="$token"; token="$(cat "$home/worker-token")" # the worker token presents a worker's role (FR-118)
rpc inbox_cancel "{\"store\":$store,\"taskId\":\"T2\",\"leadId\":\"lead-a\",\"access\":\"worker\"}"
token="$lead_token"
expect "a call that presents the worker token cannot cancel T2 (lead-only)" refused_call "$reply"
rpc inbox_tasks "{\"store\":$store,\"workerId\":\"worker-a\"}"
expect "worker-a's inbox_tasks no longer lists the cancelled T1" body_is "$reply" "v == []"
rpc inbox_wait "{\"store\":$store,\"leadId\":\"lead-a\",\"timeoutMs\":600}"
expect "the default wait lists T2 as pending, and not the cancelled T1" body_is "$reply" "[p['taskId'] for p in v['pending']] == ['T2'] and v['returned'] == []"
rpc inbox_wait "{\"store\":$store,\"leadId\":\"lead-a\",\"taskIds\":[\"T1\"],\"timeoutMs\":600}"
expect "a wait that names the cancelled T1 is refused" refused_call "$reply"
rpc inbox_return "{\"store\":$store,\"workerId\":\"worker-a\",\"taskId\":\"T1\",\"taskState\":\"done\",\"text\":\"Slice done.\"}"
expect "a return for the cancelled T1 is refused" refused_call "$reply"
expect "the return refusal says the task is cancelled" says_cancelled "$reply"
route T1 lead-a worker-c
expect "a route to the cancelled T1 is refused" refused_call "$reply"
expect "the route refusal says the task is cancelled" says_cancelled "$reply"

# The cancel frees the lead's slot: lead-b runs four tasks (its leadTaskLimit), so the fifth is queued. Cancelling one lets promotion start the fifth.
for id in T5 T6 T7 T8; do route "$id" lead-b worker-e; done
route T9 lead-b worker-e
expect "with four tasks running, lead-b's fifth route is queued" body_is "$reply" "v == {'started': False, 'queued': True}"
rpc inbox_cancel "{\"store\":$store,\"taskId\":\"T5\",\"leadId\":\"lead-b\"}"
expect "lead-b cancels T5, a running task" ok_call "$reply"
rpc inbox_promote "{\"store\":$store,\"leadId\":\"lead-b\"}"
expect "after the cancel, promotion starts the queued T9" body_is "$reply" "v == 'T9'"

# (2) Reassign: lead-a routes R1 to worker-a, then routes it again to worker-c. Only the owning lead may route it.
route R1 lead-a worker-a; expect "lead-a routes R1 to worker-a" ok_call "$reply"
route R1 lead-a worker-c; expect "lead-a routes R1 again, to worker-c" ok_call "$reply"
rpc inbox_tasks "{\"store\":$store,\"workerId\":\"worker-c\"}"
expect "the second worker's inbox_tasks lists R1" body_is "$reply" "[t['taskId'] for t in v] == ['R1']"
rpc inbox_tasks "{\"store\":$store,\"workerId\":\"worker-a\"}"
expect "the first worker's inbox_tasks no longer lists R1" body_is "$reply" "v == []"
rpc inbox_return "{\"store\":$store,\"workerId\":\"worker-a\",\"taskId\":\"R1\",\"taskState\":\"done\",\"text\":\"Slice done.\"}"
expect "a return for R1 from the first worker is refused" refused_call "$reply"
rpc inbox_return "{\"store\":$store,\"workerId\":\"worker-c\",\"taskId\":\"R1\",\"taskState\":\"done\",\"text\":\"Slice done by the second worker.\"}"
expect "a return for R1 from the second worker is recorded" ok_call "$reply"
route R1 lead-b worker-f
expect "lead-b cannot route R1 to another worker, as lead-a owns it" refused_call "$reply"

# (3) Due dates: lead-a routes D1 and D2, sets D1's due date in the past and D2's in the future.
route D1 lead-a worker-d; expect "lead-a routes D1 to worker-d" ok_call "$reply"
route D2 lead-a worker-e; expect "lead-a routes D2 to worker-e" ok_call "$reply"
rpc inbox_set_due "{\"store\":$store,\"taskId\":\"D1\",\"leadId\":\"lead-a\",\"due\":\"2020-01-01\"}"
expect "lead-a sets D1's due date to a past day" ok_call "$reply"
rpc inbox_set_due "{\"store\":$store,\"taskId\":\"D2\",\"leadId\":\"lead-a\",\"due\":\"2999-12-31\"}"
expect "lead-a sets D2's due date to a future day" ok_call "$reply"
rpc inbox_set_due "{\"store\":$store,\"taskId\":\"D2\",\"leadId\":\"lead-b\",\"due\":\"2020-01-01\"}"
expect "lead-b cannot set the due date of D2, which lead-a owns" refused_call "$reply"
rpc inbox_set_due "{\"store\":$store,\"taskId\":\"D2\",\"leadId\":\"lead-a\",\"due\":\"soon\"}"
expect "a due date that is not an ISO date is refused" refused_call "$reply"
rpc inbox_wait "{\"store\":$store,\"leadId\":\"lead-a\",\"taskIds\":[\"D1\",\"D2\"],\"timeoutMs\":600}"
expect "the wait marks D1, past its due date, overdue, and D2, due later, not overdue" body_is "$reply" "{p['taskId']: p['overdue'] for p in v['pending']} == {'D1': True, 'D2': False}"

if [ "$fails" -ne 0 ]; then echo "inbox controls (FR-117): $fails check(s) failed"; exit 1; fi
echo "inbox controls (FR-117): every check passed"
