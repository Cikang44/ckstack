#!/usr/bin/env bash
# FR-112 (S-009): a return the lead has not read survives a restart of the daemon, and of the lead. A new return is unread.
# The lead reads it with inbox.ts read --to, which saves the text and acknowledges nothing. inbox.ts ack acknowledges it only
# with the id of a note in the store that recorded it: a note that is not in the store is refused, and the return stays unread.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
daemon="$here/skills/store-contract/scripts/store-daemon.ts"
cli_script="$here/skills/store-contract/scripts/inbox.ts"
tmp="$(tmpdir)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT
fails=0
expect() { if "${@:2}"; then echo "ok:   $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }
json_is() { python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); sys.exit(0 if eval(sys.argv[2]) else 1)' "$1" "$2" 2>/dev/null; }
ok_call() { json_is "$1" "'result' in d and not d['result'].get('isError')"; }
body_is() { json_is "$1" "(lambda v: $2)(json.loads(d['result']['content'][0]['text']))"; } # body_is <reply> <expr on v, the tool's JSON value>
file_is() { [ -f "$1" ] && printf '%b' "$2" | cmp -s - "$1"; } # file_is <path> <text, with \n escapes>
refuses() { ! "$@" >/dev/null 2>&1; } # refuses <command>: the command exits non-zero
start() { # start <home> <log>: starts the daemon on the home, and waits until it listens or exits; its pid is DPID
  CKSTACK_DAEMON_HOME="$1" bun "$daemon" >"$2" 2>&1 &
  DPID=$!
  for _ in $(seq 200); do grep -q "listening on" "$2" && return 0; kill -0 "$DPID" 2>/dev/null || return 1; sleep 0.1; done
  return 1
}
restarts=0
restart() { # restart: stops the daemon and starts it again on the same home and port (config.json holds the port)
  kill "$DPID"; wait "$DPID" 2>/dev/null
  restarts=$((restarts + 1))
  start "$home" "$tmp/d$((restarts + 1)).log" || { echo "FAIL: the daemon did not restart on its port"; exit 1; }
}
port_of() { sed -n 's/.*listening on [0-9.]*:\([0-9]*\).*/\1/p' "$1"; }
n=0
rpc() { # rpc <tool> <arguments JSON>: one tools/call to the daemon; its reply is in $reply
  n=$((n + 1)); reply="$tmp/reply$n.json"
  local body; body="$(printf '{"jsonrpc":"2.0","id":%s,"method":"tools/call","params":{"name":"%s","arguments":%s}}' "$n" "$1" "$2")"
  curl -s --max-time 15 -o "$reply" -X POST -H "Authorization: Bearer $token" -H "Content-Type: application/json" --data-binary "$body" "http://127.0.0.1:$port/mcp"
}
cli() { CKSTACK_DAEMON_HOME="$home" bun "$cli_script" "$@"; } # the lead's command line, run as a new process each time
state_listed() { # state_listed <file> <state>: the lead's listing shows the return with that state
  rpc inbox_list "{\"store\":$store,\"leadId\":\"lead-a\"}"
  body_is "$reply" "[e['state'] for e in v['returns'] if e['file'] == '$1'] == ['$2']"
}
read_saves() { # read_saves <file> <text>: inbox.ts read --to saves the return's text to a file
  cli read --lead lead-a --file "$1" --to "$tmp/saved.md" --store-dir "$store_dir" >/dev/null 2>&1 && file_is "$tmp/saved.md" "$2"
}
acks() { cli ack --lead lead-a --file "$1" --note "$2" --store-dir "$store_dir" >/dev/null 2>&1; } # acks <file> <note id>
refused_ack() { refuses cli ack --lead lead-a --file "$1" --note "$2" --store-dir "$store_dir"; } # refused_ack <file> <note id>

# The fixture: one task, T1, which the test routes. The lead records the return as a note on T1 after it reads the return.
store_dir="$tmp/store"
echo '{"nodes":[{"id":"T1","title":"[TASK] restart fixture","parent":null,"labels":[],"body":""}]}' > "$tmp/seed.json"
bun "$here/skills/store-contract/scripts/study-store.ts" --seed "$store_dir" "$tmp/seed.json" >/dev/null 2>&1 || { echo "FAIL: could not seed the fixture store"; exit 1; }
store="{\"kind\":\"files\",\"dir\":\"$store_dir\"}"
text="Slice done; the tests pass."
file="T1--done--$(printf '%s' "$text" | sha256sum | cut -c1-12).md"

# The daemon: a temporary home and port 0, so it picks a free port and writes it back.
home="$tmp/home"; mkdir -p "$home"; echo '{"port": 0}' > "$home/config.json"
start "$home" "$tmp/d1.log" || { echo "FAIL: the daemon did not start on port 0"; cat "$tmp/d1.log"; exit 1; }
port="$(port_of "$tmp/d1.log")"; token="$(cat "$home/token")"

# The worker's return is recorded in the lead's inbox.
rpc inbox_route "{\"store\":$store,\"taskId\":\"T1\",\"leadId\":\"lead-a\",\"workerId\":\"worker-1\",\"specialty\":\"qa\"}"
expect "a lead routes T1 to worker-1" ok_call "$reply"
rpc inbox_return "{\"store\":$store,\"workerId\":\"worker-1\",\"taskId\":\"T1\",\"taskState\":\"done\",\"text\":\"$text\"}"
expect "worker-1 returns T1 as done" ok_call "$reply"

# (1) A new return is unread.
expect "(1) a new return is listed as unread" state_listed "$file" unread

# (2) The daemon restarts before the lead reads the return: the return is still there, and still unread.
restart
expect "(2) after a restart of the daemon, the return is still listed as unread" state_listed "$file" unread
expect "(2) the lead reads it after the restart: inbox.ts read saves its text" read_saves "$file" "$text"
expect "(2) reading does not acknowledge: the return is still unread" state_listed "$file" unread

# (3) An ack with a note that is not in the store is refused, and the return stays unread.
expect "(3) an ack with a note that is not in the store is refused" refused_ack "$file" "T1-99"
expect "(3) the refused ack leaves the return unread" state_listed "$file" unread

# (4) The lead records the return as a note on T1. An ack with that note sets the return to read, and it stays read.
rpc store_append_note "{\"store\":$store,\"nodeId\":\"T1\",\"body\":\"Return recorded: $file\"}"
expect "(4) the store records the return as a note on T1" ok_call "$reply"
note_id="$(grep -oE 'T1-[0-9]+-r[0-9a-f]{8}' "$reply" | head -1)"
expect "(4) an ack with the note that exists is accepted" acks "$file" "$note_id"
expect "(4) the return is listed as read" state_listed "$file" read
restart
expect "(4) after another restart the return stays read" state_listed "$file" read

[ "$fails" -eq 0 ] && { echo "inbox restart oracle passed"; exit 0; }
echo "FAIL: $fails check(s) failed"
exit 1
