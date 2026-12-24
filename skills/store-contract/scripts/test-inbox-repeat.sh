#!/usr/bin/env bash
# FR-113 (S-007; DEC-009): a return delivered more than once with the same text is recorded once and marked a repeat. A return
# with different text for the same task and state is written as a reply to the first, and its frontmatter names the first
# return's file in replyTo. Nothing is deleted: both texts stay in the lead's inbox and listed, and the first file does not change.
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
body_is() { json_is "$1" "(lambda v: $2)(json.loads(d['result']['content'][0]['text']))"; } # body_is <reply> <expr on v, the tool's JSON value>
file_is() { [ -f "$1" ] && printf '%b' "$2" | cmp -s - "$1"; } # file_is <path> <text, with \n escapes>
count_is() { [ "$(ls -A "$1" | wc -l)" = "$2" ]; } # count_is <folder> <n>: the folder holds n entries, and no temporary file
hash() { printf '%s' "$1" | sha256sum | cut -c1-12; }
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
done_return() { rpc inbox_return "{\"store\":$store,\"workerId\":\"worker-1\",\"taskId\":\"T1\",\"taskState\":\"done\",\"text\":\"$1\"}"; }
list_returns() { # list_returns: the lead's returns, as listReturns() gives them, in $tmp/list.json
  CKSTACK_DAEMON_HOME="$home" bun -e "import('$here/skills/store-contract/scripts/inbox.ts').then((m) => console.log(JSON.stringify(m.listReturns('lead-a'))))" >"$tmp/list.json" 2>&1
}

# The fixture: one task, T1, that is routed in the test.
store_dir="$tmp/store"
echo '{"nodes":[{"id":"T1","title":"[TASK] repeat fixture","parent":null,"labels":[],"body":""}]}' > "$tmp/seed.json"
bun "$here/skills/store-contract/scripts/study-store.ts" --seed "$store_dir" "$tmp/seed.json" >/dev/null 2>&1 || { echo "FAIL: could not seed the fixture store"; exit 1; }
store="{\"kind\":\"files\",\"dir\":\"$store_dir\"}"

# The daemon: a temporary home and port 0, so it picks a free port and writes it back.
home="$tmp/home"; mkdir -p "$home"; echo '{"port": 0}' > "$home/config.json"
start "$home" "$tmp/d1.log" || { echo "FAIL: the daemon did not start on port 0"; cat "$tmp/d1.log"; exit 1; }
port="$(port_of "$tmp/d1.log")"; token="$(cat "$home/token")"
inbox="$home/inbox/lead-a"
text_a="Slice done; the tests pass."
text_b="Slice done; one test was fixed after the first return."
text_c="Slice done; the lint fix came last."
first="T1--done--$(hash "$text_a").md"
second="T1--done--$(hash "$text_b").md"
third="T1--done--$(hash "$text_c").md"
held="T1--held--$(hash "$text_a").md"

rpc inbox_route "{\"store\":$store,\"taskId\":\"T1\",\"leadId\":\"lead-a\",\"workerId\":\"worker-1\",\"specialty\":\"qa\"}"
expect "a lead routes T1 to worker-1" ok_call "$reply"

# (1) The same text twice is one file, and the second delivery is marked a repeat.
done_return "$text_a"
expect "the first return is recorded, and is not a repeat" body_is "$reply" "v['repeat'] is False and v['file'] == '$first'"
expect "the first return's file holds its text, with no frontmatter" file_is "$inbox/$first" "$text_a"
done_return "$text_a"
expect "the same text delivered again is marked a repeat (repeat: true)" body_is "$reply" "v['repeat'] is True"
expect "the same text twice is one file" count_is "$inbox" 1

# (2) Different text for the same task and state is a second file, a reply whose replyTo names the first.
done_return "$text_b"
expect "different text for the same task and state is recorded as a reply to the first" body_is "$reply" "v['repeat'] is False and v['file'] == '$second' and v['replyTo'] == '$first'"
expect "the reply's file opens with replyTo: the first file's name, then its text" file_is "$inbox/$second" "---\nreplyTo: $first\n---\n\n$text_b"
expect "the first return's file is unchanged by the reply" file_is "$inbox/$first" "$text_a"
done_return "$text_c"
expect "a third text is a reply to the first too, not to the reply before it" file_is "$inbox/$third" "---\nreplyTo: $first\n---\n\n$text_c"
done_return "$text_b"
expect "a repeat of the reply is marked a repeat and writes nothing" body_is "$reply" "v['repeat'] is True"
expect "the folder holds the first return and its two replies, and no temporary file" count_is "$inbox" 3

# The same text in another state is not a reply: the rule is the same task and the same state.
rpc inbox_return "{\"store\":$store,\"workerId\":\"worker-1\",\"taskId\":\"T1\",\"taskState\":\"held\",\"reason\":\"usage-limit\",\"text\":\"$text_a\"}"
expect "the same text as a held return is a first return of its own state, with no replyTo" file_is "$inbox/$held" "hold: usage-limit\n\n$text_a"

# (3) Both texts stay listed, with the reply link, and neither is lost.
list_returns
expect "the lead's listing shows every return, with replyTo on the two replies only" json_is "$tmp/list.json" "sorted((e['file'], e['replyTo']) for e in d) == sorted([('$first', None), ('$second', '$first'), ('$third', '$first'), ('$held', None)])"
expect "both texts are still on disk: the first is unchanged and the reply holds its text" file_is "$inbox/$second" "---\nreplyTo: $first\n---\n\n$text_b"

# The daemon restarts: the returns and their links are still there.
kill "$DPID"; wait "$DPID" 2>/dev/null
start "$home" "$tmp/d2.log" || { echo "FAIL: the daemon did not restart on its port"; cat "$tmp/d2.log"; exit 1; }
list_returns
expect "after a restart, the listing still shows the reply linked to the first" json_is "$tmp/list.json" "sorted((e['file'], e['replyTo']) for e in d) == sorted([('$first', None), ('$second', '$first'), ('$third', '$first'), ('$held', None)])"

[ "$fails" -eq 0 ] && { echo "inbox repeat oracle passed"; exit 0; }
echo "FAIL: $fails check(s) failed"
exit 1
