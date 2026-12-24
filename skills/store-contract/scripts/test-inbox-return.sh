#!/usr/bin/env bash
# FR-111 and FR-114 (S-007): a lead routes a task to a named worker, and the worker's return is recorded in the lead's inbox
# under the daemon home. The return stays there after the worker's session is gone: its name is not used again, and the
# daemon is restarted before the record is read. A return for a task not routed to the caller is refused and writes nothing.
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
file_is() { [ -f "$1" ] && printf '%b' "$2" | cmp -s - "$1"; } # file_is <path> <text, with \n escapes>
no_file_for() { ! ls "$1" 2>/dev/null | grep -q "^$2--"; } # no_file_for <folder> <taskId>: no return of that task
folder_has_two() { [ "$(ls -A "$1" | wc -l)" = 2 ]; } # the folder holds exactly the two records, and no temporary file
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

# The fixture: T1 is routed in the test, T2 never is, and T9 is Canceled.
store_dir="$tmp/store"
echo '{"nodes":[{"id":"T1","title":"[TASK] route fixture","parent":null,"labels":[],"body":""},{"id":"T2","title":"[TASK] unrouted fixture","parent":null,"labels":[],"body":""},{"id":"T9","title":"[TASK] canceled fixture","parent":null,"labels":[],"body":"","state":"canceled"}]}' > "$tmp/seed.json"
bun "$here/skills/store-contract/scripts/study-store.ts" --seed "$store_dir" "$tmp/seed.json" >/dev/null 2>&1 || { echo "FAIL: could not seed the fixture store"; exit 1; }
store="{\"kind\":\"files\",\"dir\":\"$store_dir\"}"

# The daemon: a temporary home and port 0, so it picks a free port and writes it back.
home="$tmp/home"; mkdir -p "$home"; echo '{"port": 0}' > "$home/config.json"
start "$home" "$tmp/d1.log" || { echo "FAIL: the daemon did not start on port 0"; cat "$tmp/d1.log"; exit 1; }
port="$(port_of "$tmp/d1.log")"; token="$(cat "$home/token")"
inbox="$home/inbox/lead-a"
text_done="Slice done; the tests pass."
text_held="Paused at the usage limit."
hash_done="$(printf '%s' "$text_done" | sha256sum | cut -c1-12)"
hash_held="$(printf '%s' "$text_held" | sha256sum | cut -c1-12)"

# Routing (FR-114): a route names a specialty, a task that is not Canceled, and the owning lead.
rpc inbox_route "{\"store\":$store,\"taskId\":\"T1\",\"leadId\":\"lead-a\",\"workerId\":\"worker-1\",\"specialty\":\"qa\"}"
expect "a lead routes T1 to worker-1 under the specialty qa" ok_call "$reply"
rpc store_list_notes "{\"store\":$store,\"nodeId\":\"T1\"}"
expect "the routing note is on T1's node, in the form routed: worker=... lead=... specialty=..." body_is "$reply" "v['notes'][0]['body'] == 'routed: worker=worker-1 lead=lead-a specialty=qa state=running' and len(v['notes']) == 1"
rpc inbox_route "{\"store\":$store,\"taskId\":\"T1\",\"leadId\":\"lead-a\",\"workerId\":\"worker-1\"}"
expect "a route without a specialty is refused by its schema (-32602, naming specialty)" json_is "$reply" "d.get('error', {}).get('code') == -32602 and 'specialty' in d['error']['message']"
rpc inbox_route "{\"store\":$store,\"taskId\":\"T9\",\"leadId\":\"lead-a\",\"workerId\":\"worker-1\",\"specialty\":\"qa\"}"
expect "a route to a Canceled task is refused" refused_call "$reply"
rpc inbox_route "{\"store\":$store,\"taskId\":\"T1\",\"leadId\":\"lead-b\",\"workerId\":\"worker-2\",\"specialty\":\"engineer\"}"
expect "a route by a lead who does not own T1 is refused" refused_call "$reply"

# Returns (FR-111): the worker's return is recorded under the owning lead, in a file named by task, state and hash.
rpc inbox_return "{\"store\":$store,\"workerId\":\"worker-1\",\"taskId\":\"T1\",\"taskState\":\"done\",\"text\":\"$text_done\"}"
expect "worker-1 returns T1 as done" ok_call "$reply"
expect "the return is the lead's inbox file T1--done--<hash>.md, with the text" file_is "$inbox/T1--done--$hash_done.md" "$text_done"
rpc inbox_return "{\"store\":$store,\"workerId\":\"worker-1\",\"taskId\":\"T1\",\"taskState\":\"done\",\"text\":\"$text_done\"}"
expect "the same return again is marked a repeat" body_is "$reply" "v['repeat'] is True"
rpc inbox_return "{\"store\":$store,\"workerId\":\"worker-1\",\"taskId\":\"T1\",\"taskState\":\"held\",\"reason\":\"usage-limit\",\"text\":\"$text_held\"}"
expect "a held return with its reason is recorded like any other return" ok_call "$reply"
expect "the held file opens with its reason, then the text" file_is "$inbox/T1--held--$hash_held.md" "hold: usage-limit\n\n$text_held"
rpc inbox_return "{\"store\":$store,\"workerId\":\"worker-1\",\"taskId\":\"T1\",\"taskState\":\"held\",\"text\":\"$text_held\"}"
expect "a held return with no reason is refused" refused_call "$reply"
rpc inbox_return "{\"store\":$store,\"workerId\":\"worker-2\",\"taskId\":\"T1\",\"taskState\":\"done\",\"text\":\"not mine\"}"
expect "a return by a worker T1 was not routed to is refused" refused_call "$reply"
rpc inbox_return "{\"store\":$store,\"workerId\":\"worker-1\",\"taskId\":\"T2\",\"taskState\":\"done\",\"text\":\"unrouted\"}"
expect "a return naming an unrouted task (T2) is refused" refused_call "$reply"
expect "the refused returns wrote no file, and the repeat is recorded once: the folder holds the done and held files only" folder_has_two "$inbox"
expect "no return of T2 was written" no_file_for "$inbox" T2

# The worker's session ends: its name is not used again, and the daemon restarts. The return must still be on disk.
kill "$DPID"; wait "$DPID" 2>/dev/null
start "$home" "$tmp/d2.log" || { echo "FAIL: the daemon did not restart on its port"; cat "$tmp/d2.log"; exit 1; }
expect "after the worker's session and a daemon restart, the lead's folder still holds the done return" file_is "$inbox/T1--done--$hash_done.md" "$text_done"
expect "and the folder still holds the done and held files, with no temporary files left behind" folder_has_two "$inbox"

[ "$fails" -eq 0 ] && { echo "inbox return oracle passed"; exit 0; }
echo "FAIL: $fails check(s) failed"
exit 1
