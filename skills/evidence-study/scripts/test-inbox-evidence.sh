#!/usr/bin/env bash
# S-011 (T-012; FR-111, FR-114): one evidence-study round trip through the inbox. The route and the worker's return are the
# daemon's MCP tools (inbox.ts has no route or return command), so they are called over the daemon's JSON-RPC, as the worker's
# store shim would call them. The lead's wait, read and ack are inbox.ts. The lead waits in the background, the worker returns,
# the wait ends, the text is saved to a WS file, the store note that records the return is appended to the task node, and the
# return is acknowledged with that note's id. The return is unread until the ack, and read after it.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
inboxts="$here/skills/store-contract/scripts/inbox.ts"
daemon="$here/skills/store-contract/scripts/store-daemon.ts"
tmp="$(tmpdir)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT
fails=0
expect() { if "${@:2}"; then echo "ok:   $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }
ok_call() { python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); sys.exit(0 if "result" in d and not d["result"].get("isError") else 1)' "$1" 2>/dev/null; }
file_holds() { printf '%s' "$2" | cmp -s - "$1"; } # file_holds <path> <exact text>
state_of() { bun "$inboxts" list --lead lead-a --store-dir "$store_dir" | python3 -I -c 'import json, sys; rows = json.load(sys.stdin)["returns"]; print(next((r["state"] for r in rows if r["file"] == sys.argv[1]), "missing"))' "$1"; }
n=0
rpc() { # rpc <tool> <arguments JSON>: one tools/call to the daemon; its reply is in $reply
  n=$((n + 1)); reply="$tmp/reply$n.json"
  local body; body="$(printf '{"jsonrpc":"2.0","id":%s,"method":"tools/call","params":{"name":"%s","arguments":%s}}' "$n" "$1" "$2")"
  curl -s --max-time 15 -o "$reply" -X POST -H "Authorization: Bearer $token" -H "Content-Type: application/json" --data-binary "$body" "http://127.0.0.1:$port/mcp"
}

# The fixture: one task node, T1.
store_dir="$tmp/store"
echo '{"nodes":[{"id":"T1","title":"[TASK] evidence fixture","parent":null,"labels":[],"body":""}]}' > "$tmp/seed.json"
bun "$here/skills/store-contract/scripts/study-store.ts" --seed "$store_dir" "$tmp/seed.json" >/dev/null 2>&1 || { echo "FAIL: could not seed the fixture store"; exit 1; }
store="{\"kind\":\"files\",\"dir\":\"$store_dir\"}"

# The daemon, on a temporary home and port 0; it writes the port it picked back to config.json, which inbox.ts reads.
home="$tmp/home"; mkdir -p "$home"; echo '{"port": 0}' > "$home/config.json"
CKSTACK_DAEMON_HOME="$home" bun "$daemon" > "$tmp/daemon.log" 2>&1 &
for _ in $(seq 200); do grep -q "listening on" "$tmp/daemon.log" && break; sleep 0.1; done
grep -q "listening on" "$tmp/daemon.log" || { echo "FAIL: the daemon did not start"; cat "$tmp/daemon.log"; exit 1; }
port="$(sed -n 's/.*listening on [0-9.]*:\([0-9]*\).*/\1/p' "$tmp/daemon.log")"; token="$(cat "$home/token")"
export CKSTACK_DAEMON_HOME="$home"

# The lead routes T1 to a worker, then waits in the background for its return.
rpc inbox_route "{\"store\":$store,\"taskId\":\"T1\",\"leadId\":\"lead-a\",\"workerId\":\"worker-1\",\"specialty\":\"engineer\"}"
expect "the lead routes T1 to worker-1 under lead-a" ok_call "$tmp/reply$n.json"
bun "$inboxts" wait --lead lead-a --tasks T1 --timeout-ms 20000 --store-dir "$store_dir" > "$tmp/wait.json" 2>&1 &
wait_pid=$!

# The worker returns its finding through inbox_return. The wait ends once the return is in the lead's inbox.
finding="[EV] Findings: the store speaks MCP -> F1.1 (primary/direct). Gaps: none in the one source read. Calls used: 2."
rpc inbox_return "{\"store\":$store,\"workerId\":\"worker-1\",\"taskId\":\"T1\",\"taskState\":\"done\",\"text\":\"$finding\"}"
expect "worker-1 returns its finding for T1 through inbox_return" ok_call "$tmp/reply$n.json"
wait "$wait_pid"; expect "the lead's wait ends with exit 0" [ "$?" -eq 0 ]
file="$(python3 -I -c 'import json, re, sys; d = json.load(open(sys.argv[1])); r = d["returned"]; print(r[0]["file"] if d["done"] and len(r) == 1 and r[0]["taskId"] == "T1" and r[0]["taskState"] == "done" and re.fullmatch(r"T1--done--[0-9a-f]{12}\.md", r[0]["file"]) else "")' "$tmp/wait.json" 2>/dev/null)"
expect "the wait reports T1's done return, by its file name" [ -n "$file" ]
expect "the return is unread before the lead acts on it" [ "$(state_of "$file")" = unread ]

# The lead saves the text to its WS file. Reading it marks nothing read.
bun "$inboxts" read --lead lead-a --file "$file" --to "$tmp/WS1.md" --store-dir "$store_dir" >/dev/null 2>&1
expect "the lead saves the return's text to WS1.md with read --to" file_holds "$tmp/WS1.md" "$finding"
expect "reading the return does not mark it read" [ "$(state_of "$file")" = unread ]

# The lead records the return as a note on T1, and takes the note's id from the store.
rpc store_append_note "{\"store\":$store,\"nodeId\":\"T1\",\"body\":\"return $file saved to WS1.md\"}"
expect "the return is recorded as a note on T1" ok_call "$tmp/reply$n.json"
note_id="$(python3 -I -c 'import json, sys; print(json.loads(json.load(open(sys.argv[1]))["result"]["content"][0]["text"])["id"])' "$tmp/reply$n.json" 2>/dev/null)"
expect "the note's id is taken from the store" [ -n "$note_id" ]

# An ack with a note that is not on T1 is refused, and the return stays unread.
bun "$inboxts" ack --lead lead-a --file "$file" --note no-such-note --store-dir "$store_dir" >/dev/null 2>&1; bad_rc=$?
expect "an ack whose note is not on T1 is refused" [ "$bad_rc" -ne 0 ]
expect "the refused ack leaves the return unread" [ "$(state_of "$file")" = unread ]

# The lead acknowledges with the note's id, and only now is the return read.
bun "$inboxts" ack --lead lead-a --file "$file" --note "$note_id" --store-dir "$store_dir" >/dev/null 2>&1; ack_rc=$?
expect "the lead acks the return with the note's id" [ "$ack_rc" -eq 0 ]
expect "the return is read after the ack" [ "$(state_of "$file")" = read ]

# The skill text carries the change. Each check is also run against the base text (git show 45cd25a:<file>), where it must fail.
skill="$here/skills/evidence-study/SKILL.md"; runbook="$here/skills/evidence-study/references/runbook.md"; t3="$here/skills/evidence-study/references/t3-runtime.md"
lacks() { ! grep -Eiq "$1" "$2"; } # lacks <pattern> <file>: no line of the file matches
has() { grep -Eq "$1" "$2"; }      # has <pattern> <file>: some line of the file matches
inband='in-band|require the findings in|return findings in' # a line that tells a subagent to return its findings in its reply or in-band
expect "SKILL.md has no line that tells a subagent to return findings in-band" lacks "$inband" "$skill"
expect "runbook.md has no line that tells a subagent to return findings in-band" lacks "$inband" "$runbook"
expect "SKILL.md declares access: worker for a worker" has 'access: worker' "$skill"
expect "SKILL.md acks a return with --note" has 'ack --lead .*--note' "$skill"
expect "runbook.md acks a return with --note" has 'inbox\.ts ack .*--note' "$runbook"
expect "t3-runtime.md does not name the reply or output as the return path" lacks '^\| Reply \||findings are in `output`|Accept a run only when `output`' "$t3"

[ "$fails" -eq 0 ] && { echo "inbox evidence oracle passed"; exit 0; }
echo "FAIL: $fails check(s) failed"
exit 1
