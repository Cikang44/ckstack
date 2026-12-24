#!/usr/bin/env bash
# FR-115 (S-010, FR-118): a call that presents the worker token is refused each lead tool before anything runs: the note and
# document writes, an inbox lead tool, and an itsaplan tool on the proxy, with or without a declared access. The refusal
# names inbox_return and writes nothing. A worker token may call a store read tool and inbox_return. A call that presents
# the lead token is accepted with or without a declared access, because the token decides the role (FR-116, FR-118).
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
refused_by_access() { json_is "$1" "'result' not in d and d.get('error', {}).get('code') == -32001 and 'inbox_return' in d['error']['message']"; }
notes_are() { json_is "$1" "len(json.loads(d['result']['content'][0]['text'])['notes']) == $2"; }
body_is() { json_is "$1" "(lambda v: $2)(json.loads(d['result']['content'][0]['text']))"; } # body_is <reply> <expr on v, the tool's JSON value>
file_is() { [ -f "$1" ] && printf '%b' "$2" | cmp -s - "$1"; } # file_is <path> <text, with \n escapes>
start() { # start <home> <log>: starts the daemon on the home, and waits until it listens or exits
  CKSTACK_DAEMON_HOME="$1" bun "$daemon" >"$2" 2>&1 &
  local pid=$!
  for _ in $(seq 200); do grep -q "listening on" "$2" && return 0; kill -0 "$pid" 2>/dev/null || return 1; sleep 0.1; done
  return 1
}
port_of() { sed -n 's/.*listening on [0-9.]*:\([0-9]*\).*/\1/p' "$1"; }
n=0
post() { # post <path> <tool> <arguments JSON>: one tools/call to that daemon path, presenting $token; its reply is in $reply
  n=$((n + 1)); reply="$tmp/reply$n.json"
  local body; body="$(printf '{"jsonrpc":"2.0","id":%s,"method":"tools/call","params":{"name":"%s","arguments":%s}}' "$n" "$2" "$3")"
  curl -s --max-time 15 -o "$reply" -X POST -H "Authorization: Bearer $token" -H "Content-Type: application/json" --data-binary "$body" "http://127.0.0.1:$port$1"
}
rpc() { post /mcp "$@"; }

# The fixture: node 3 holds one note, document doc holds "map v1" at version 1, and T1 is a task no one routes yet.
store_dir="$tmp/store"
echo '{"nodes":[{"id":"1","title":"[STUDY] worker fixture","parent":null,"labels":[],"body":""},{"id":"3","title":"[LEDGER] Facts","parent":"1","labels":["ledger"],"body":""},{"id":"T1","title":"[TASK] worker fixture","parent":null,"labels":[],"body":""}],"notes":[{"nodeId":"3","id":"3-1","body":"**F1.1** seeded","replyTo":null}],"documents":[{"id":"doc","title":"Map","parent":"1","text":"map v1","version":1}]}' > "$tmp/seed.json"
bun "$here/skills/store-contract/scripts/study-store.ts" --seed "$store_dir" "$tmp/seed.json" >/dev/null 2>&1 || { echo "FAIL: could not seed the fixture store"; exit 1; }
store="{\"kind\":\"files\",\"dir\":\"$store_dir\"}"

# The daemon: a temporary home and port 0, with one itsaplan project whose base refuses connections, so a proxied call
# that is forwarded gets "itsaplan unreachable", and one that is refused never reaches it.
home="$tmp/home"; mkdir -p "$home"; echo "test-key" > "$tmp/key"
printf '{"port": 0, "projects": {"p": {"base": "http://127.0.0.1:1", "keyFile": "%s"}}}\n' "$tmp/key" > "$home/config.json"
start "$home" "$tmp/d.log" || { echo "FAIL: the daemon did not start on port 0"; cat "$tmp/d.log"; exit 1; }
port="$(port_of "$tmp/d.log")"
lead="$(cat "$home/token")"; worker="$(cat "$home/worker-token")" # the two role tokens; each call below presents one of them
inbox="$home/inbox/lead-a"
text_done="Slice done; the tests pass."
hash_done="$(printf '%s' "$text_done" | sha256sum | cut -c1-12)"

# The worker token: each lead write is refused, with or without a declared access, and nothing is written.
token="$worker"
rpc store_append_note "{\"store\":$store,\"access\":\"worker\",\"nodeId\":\"3\",\"body\":\"**F9.1** a worker's note\"}"
expect "worker token: store_append_note with access worker is refused, and the message names inbox_return" refused_by_access "$reply"
rpc store_append_note "{\"store\":$store,\"nodeId\":\"3\",\"body\":\"**F9.2** a worker's note with no access\"}"
expect "worker token: store_append_note with no access argument is refused too" refused_by_access "$reply"
rpc store_write_document "{\"store\":$store,\"access\":\"worker\",\"id\":\"doc\",\"text\":\"worker edit\",\"version\":1}"
expect "worker token: store_write_document is refused, and the message names inbox_return" refused_by_access "$reply"
rpc store_read_document "{\"store\":$store,\"id\":\"doc\"}"
expect "the refused document write changed nothing: version 1 still reads map v1" body_is "$reply" "v['text'] == 'map v1' and v['version'] == 1"
rpc store_list_notes "{\"store\":$store,\"access\":\"worker\",\"nodeId\":\"3\"}"
expect "worker token: store_list_notes is accepted" ok_call "$reply"
expect "node 3 still holds its one seeded note" notes_are "$reply" 1

# A worker token's inbox lead tool is refused: a route writes no routing note. The lead token routes T1.
rpc inbox_route "{\"store\":$store,\"access\":\"worker\",\"taskId\":\"T1\",\"leadId\":\"lead-a\",\"workerId\":\"worker-1\",\"specialty\":\"qa\"}"
expect "worker token: inbox_route is refused, and the message names inbox_return" refused_by_access "$reply"
token="$lead"
rpc inbox_route "{\"store\":$store,\"taskId\":\"T1\",\"leadId\":\"lead-a\",\"workerId\":\"worker-1\",\"specialty\":\"qa\"}"
expect "a lead's route (lead token, no access argument) is accepted" ok_call "$reply"
rpc store_list_notes "{\"store\":$store,\"nodeId\":\"T1\"}"
expect "T1 holds one note, the lead's routing note: the refused route wrote none" notes_are "$reply" 1

# The worker token may return through inbox_return, which is open to a worker.
token="$worker"
rpc inbox_return "{\"store\":$store,\"access\":\"worker\",\"workerId\":\"worker-1\",\"taskId\":\"T1\",\"taskState\":\"done\",\"text\":\"$text_done\"}"
expect "worker token: inbox_return is accepted" ok_call "$reply"
expect "the return is in the lead's inbox" file_is "$inbox/T1--done--$hash_done.md" "$text_done"

# The lead token: a call with no access argument, one that declares access worker, and one that declares lead, all append
# (FR-116, FR-118). The declared access does not change the role.
token="$lead"
rpc store_append_note "{\"store\":$store,\"nodeId\":\"3\",\"body\":\"**F1.2** a lead's note\"}"
expect "lead token, no access argument: store_append_note appends a note" ok_call "$reply"
rpc store_append_note "{\"store\":$store,\"access\":\"worker\",\"nodeId\":\"3\",\"body\":\"**F1.3** a lead token with a declared worker access\"}"
expect "lead token with access worker declared still appends: the token decides the role" ok_call "$reply"
rpc store_append_note "{\"store\":$store,\"access\":\"lead\",\"nodeId\":\"3\",\"body\":\"**F1.4** a declared lead's note\"}"
expect "lead token, access lead: store_append_note appends a note" ok_call "$reply"
rpc store_list_notes "{\"store\":$store,\"nodeId\":\"3\"}"
expect "node 3 now holds four notes: the seeded one and the three lead appends" notes_are "$reply" 4

# An access that is neither lead nor worker is refused by its schema.
rpc store_list_notes "{\"store\":$store,\"access\":\"admin\",\"nodeId\":\"3\"}"
expect "an access that is neither lead nor worker is refused with -32602" json_is "$reply" "d.get('error', {}).get('code') == -32602"

# The itsaplan proxy: the worker token's writes are refused before anything is forwarded; the lead token's are forwarded,
# with or without a declared access.
token="$worker"
post /itsaplan/p/mcp add_comment '{"access":"worker","issueId":1,"body":"a worker comment"}'
expect "worker token: an itsaplan write (add_comment) is refused on the proxy, and the message names inbox_return" refused_by_access "$reply"
post /itsaplan/p/mcp add_comment '{"issueId":1,"body":"a worker comment with no access"}'
expect "worker token: a proxied add_comment with no access argument is refused too" refused_by_access "$reply"
token="$lead"
post /itsaplan/p/mcp add_comment '{"issueId":1,"body":"a lead comment"}'
expect "lead token: an itsaplan write (no access argument) is forwarded to the project's base" json_is "$reply" "'itsaplan unreachable' in d.get('error', {}).get('message', '')"
post /itsaplan/p/mcp add_comment '{"access":"worker","issueId":1,"body":"a lead token with a declared worker access"}'
expect "lead token with access worker declared is forwarded: the token decides the role" json_is "$reply" "'itsaplan unreachable' in d.get('error', {}).get('message', '')"

[ "$fails" -eq 0 ] && { echo "store worker refusal: every check passed"; exit 0; }
echo "FAIL: $fails check(s) failed"
exit 1
