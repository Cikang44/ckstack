#!/usr/bin/env bash
# S-008 (archive and restore; FR-112): a closed study's inbox folder moves to inbox-archive/<leadId>/ and back, through
# inbox.ts archive and restore, and the daemon's inbox_archive and inbox_restore. archive refuses while any return is unread,
# so no return is lost; nothing is deleted. restore refuses when the inbox folder already exists.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
daemon="$here/skills/store-contract/scripts/store-daemon.ts"
cli_script="$here/skills/store-contract/scripts/inbox.ts"
tmp="$(tmpdir)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT
fails=0
expect() { if "${@:2}"; then echo "ok:   $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }
ok_call() { python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); sys.exit(0 if "result" in d and not d["result"].get("isError") else 1)' "$1" 2>/dev/null; }
state_is() { python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); v = json.loads(d["result"]["content"][0]["text"]); sys.exit(0 if [e["state"] for e in v["returns"] if e["file"] == sys.argv[2]] == [sys.argv[3]] else 1)' "$1" "$2" "$3" 2>/dev/null; }
note_id_of() { python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); print(json.loads(d["result"]["content"][0]["text"])["id"])' "$1" 2>/dev/null; }
file_is() { [ -f "$1" ] && printf '%b' "$2" | cmp -s - "$1"; } # file_is <path> <text, with \n escapes>
refuses() { ! "$@" >/dev/null 2>&1; } # refuses <command>: the command exits non-zero
refused_because() { # refused_because <text> <command...>: the command exits non-zero, and its message has the text
  local out; out="$("${@:2}" 2>&1)" && return 1
  grep -q "$1" <<<"$out"
}
start() { # start <home> <log>: starts the daemon on the home, and waits until it listens or exits
  CKSTACK_DAEMON_HOME="$1" bun "$daemon" >"$2" 2>&1 &
  local pid=$!
  for _ in $(seq 200); do grep -q "listening on" "$2" && return 0; kill -0 "$pid" 2>/dev/null || return 1; sleep 0.1; done
  return 1
}
port_of() { sed -n 's/.*listening on [0-9.]*:\([0-9]*\).*/\1/p' "$1"; }
n=0
rpc() { # rpc <tool> <arguments JSON>: one tools/call to the daemon; its reply is in $reply
  n=$((n + 1)); reply="$tmp/reply$n.json"
  local body; body="$(printf '{"jsonrpc":"2.0","id":%s,"method":"tools/call","params":{"name":"%s","arguments":%s}}' "$n" "$1" "$2")"
  curl -s --max-time 15 -o "$reply" -X POST -H "Authorization: Bearer $token" -H "Content-Type: application/json" --data-binary "$body" "http://127.0.0.1:$port/mcp"
}
cli() { CKSTACK_DAEMON_HOME="$home" bun "$cli_script" "$@" --store-dir "$store_dir"; } # the lead's command line, run as a new process; the store is named last
read_saves() { # read_saves <file> <text>: inbox.ts read --to saves the return's text to a file
  CKSTACK_DAEMON_HOME="$home" bun "$cli_script" read --lead lead-a --file "$1" --to "$tmp/saved.md" --store-dir "$store_dir" >/dev/null 2>&1 && file_is "$tmp/saved.md" "$2"
}
state_listed() { # state_listed <file> <state>: the lead's listing shows the return with that state
  rpc inbox_list "{\"store\":$store,\"leadId\":\"lead-a\"}"
  state_is "$reply" "$1" "$2"
}
acks() { # acks <file> <note id>: inbox.ts ack, with the note that recorded the return
  CKSTACK_DAEMON_HOME="$home" bun "$cli_script" ack --lead lead-a --file "$1" --note "$2" --store-dir "$store_dir" >/dev/null 2>&1
}
records() { # records <task id> <file>: appends the store note that records a return on its task node; its id is in $note
  rpc store_append_note "{\"store\":$store,\"nodeId\":\"$1\",\"body\":\"Return recorded: $2\"}"
  note="$(note_id_of "$reply")"; [ -n "$note" ]
}
unarchived() { [ -f "$inbox/$file1" ] && [ ! -e "$archive" ]; } # the return is in the inbox folder, and no archive exists
archived() { [ ! -e "$inbox" ] && [ -d "$archive" ]; }          # the inbox folder is gone, and the archive holds it
restored() { [ ! -e "$archive" ] && [ "$(ls -A "$inbox")" = "$before" ]; } # the archive is gone, and the inbox holds the same files
both_kept() { [ -f "$archive/$file1" ] && [ -f "$inbox/$file2" ]; } # the archive holds the first return, and the inbox the second

store_dir="$tmp/store"
echo '{"nodes":[{"id":"T1","title":"[TASK] archive fixture one","parent":null,"labels":[],"body":""},{"id":"T2","title":"[TASK] archive fixture two","parent":null,"labels":[],"body":""}]}' > "$tmp/seed.json"
bun "$here/skills/store-contract/scripts/study-store.ts" --seed "$store_dir" "$tmp/seed.json" >/dev/null 2>&1 || { echo "FAIL: could not seed the fixture store"; exit 1; }
store="{\"kind\":\"files\",\"dir\":\"$store_dir\"}"
text1="Slice one done; the tests pass."
text2="Slice two done; no changes needed."
file1="T1--done--$(printf '%s' "$text1" | sha256sum | cut -c1-12).md"
file2="T2--done--$(printf '%s' "$text2" | sha256sum | cut -c1-12).md"

# The daemon: a temporary home and port 0, so it picks a free port and writes it back.
home="$tmp/home"; mkdir -p "$home"; echo '{"port": 0}' > "$home/config.json"
start "$home" "$tmp/d.log" || { echo "FAIL: the daemon did not start on port 0"; cat "$tmp/d.log"; exit 1; }
port="$(port_of "$tmp/d.log")"; token="$(cat "$home/token")"
inbox="$home/inbox/lead-a"; archive="$home/inbox-archive/lead-a"

# Two tasks, each routed to worker-1 under lead-a, each returned as done: the lead's inbox holds two unread returns.
rpc inbox_route "{\"store\":$store,\"taskId\":\"T1\",\"leadId\":\"lead-a\",\"workerId\":\"worker-1\",\"specialty\":\"qa\"}"
expect "a lead routes T1 to worker-1" ok_call "$reply"
rpc inbox_return "{\"store\":$store,\"workerId\":\"worker-1\",\"taskId\":\"T1\",\"taskState\":\"done\",\"text\":\"$text1\"}"
expect "worker-1 returns T1 as done" ok_call "$reply"

# (1) archive refuses while a return is unread, and the folder is untouched.
expect "(1) archive refuses while a return is unread" refused_because "unread" cli archive --lead lead-a
expect "(1) the refused archive leaves the folder in the inbox, with its return" unarchived
expect "(1) the return is still unread" state_listed "$file1" unread

# (2) once the return is acknowledged, archive moves the folder, and nothing is deleted.
records T1 "$file1"; note1="$note"
expect "(2) the store records the return as a note on T1" [ -n "$note1" ]
expect "(2) an ack with that note sets the return to read" acks "$file1" "$note1"
before="$(ls -A "$inbox")"
expect "(2) archive moves the folder once every return is read" cli archive --lead lead-a
expect "(2) the inbox folder is gone and the archive holds it" archived
expect "(2) nothing is deleted: the archive holds the same files as the inbox did" [ "$(ls -A "$archive")" = "$before" ]
expect "(2) the return's text is intact in the archive" file_is "$archive/$file1" "$text1"

# (3) restore moves the folder back, and the return can still be read, still read.
expect "(3) restore moves the archive back to the inbox" cli restore --lead lead-a
expect "(3) the archive is gone and the inbox folder holds the same files" restored
expect "(3) the return can still be read after restore" read_saves "$file1" "$text1"
expect "(3) the return is still listed as read after restore" state_listed "$file1" read

# (4) restore refuses when the inbox folder already exists. The archive is made again, and a new return
# (unread) recreates the inbox folder, so both folders exist; restore must leave both as they are.
expect "(4) the folder is archived again once read" cli archive --lead lead-a
rpc inbox_route "{\"store\":$store,\"taskId\":\"T2\",\"leadId\":\"lead-a\",\"workerId\":\"worker-1\",\"specialty\":\"qa\"}"
expect "(4) a lead routes T2 to worker-1" ok_call "$reply"
rpc inbox_return "{\"store\":$store,\"workerId\":\"worker-1\",\"taskId\":\"T2\",\"taskState\":\"done\",\"text\":\"$text2\"}"
expect "(4) worker-1 returns T2 as done, into a new inbox folder" ok_call "$reply"
expect "(4) restore refuses when the inbox folder already exists" refused_because "already exists" cli restore --lead lead-a
expect "(4) the refused restore leaves both folders as they were" both_kept

# (5) archive refuses when the archive folder already exists: T2's return is read first, so only the archive stands in the way.
records T2 "$file2"; note2="$note"
expect "(5) an ack for T2's return with its note is accepted" acks "$file2" "$note2"
expect "(5) archive refuses when the archive folder already exists" refused_because "already exists" cli archive --lead lead-a
expect "(5) the refused archive leaves both folders as they were" both_kept

[ "$fails" -eq 0 ] && { echo "inbox archive oracle passed"; exit 0; }
echo "FAIL: $fails check(s) failed"
exit 1
