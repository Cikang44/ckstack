#!/usr/bin/env bash
# Oracle for FR-105 (S-005): two stdio store shims share one store daemon and one study store. Each shim appends forty
# notes and writes the same document once, at the same time as the other. Every write a shim reports as applied is in
# the store, no write it reports as failed is in the store, and the document holds the text of the applied write at one version.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd)"
scripts="$here/skills/store-contract/scripts"
tmp="$(mktemp -d)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT

# One daemon on a temporary home, on the port it picks (port 0), so the test never uses the default port.
home="$tmp/home"; mkdir -p "$home"; echo '{"port": 0}' > "$home/config.json"
CKSTACK_DAEMON_HOME="$home" bun "$scripts/store-daemon.ts" > "$tmp/daemon.log" 2>&1 &
for _ in $(seq 200); do grep -q "listening on" "$tmp/daemon.log" && break; sleep 0.1; done
grep -q "listening on" "$tmp/daemon.log" || { echo "FAIL: the daemon did not start"; cat "$tmp/daemon.log"; exit 1; }

store="$tmp/store"
echo '{"nodes":[{"id":"1","title":"[STUDY] concurrency fixture","parent":null,"labels":[],"body":""},{"id":"3","title":"[LEDGER] Facts","parent":"1","labels":["ledger"],"body":""}],"notes":[],"documents":[{"id":"doc","title":"Map","parent":"1","text":"seed","version":1}]}' > "$tmp/seed.json"
bun "$scripts/study-store.ts" --seed "$store" "$tmp/seed.json" >/dev/null 2>&1 || { echo "FAIL: could not seed the store"; exit 1; }

python3 -I - "$store" "$tmp" <<'PY' || { echo "FAIL: could not write the requests"; exit 1; }
import json, sys
store, tmp = sys.argv[1], sys.argv[2]
where = {"kind": "files", "dir": store}
def call(id, name, arguments):
    return json.dumps({"jsonrpc": "2.0", "id": id, "method": "tools/call", "params": {"name": name, "arguments": {"store": where, **arguments}}})
for who in ("A", "B"):
    with open(f"{tmp}/in-{who}.jsonl", "w") as f:
        for i in range(1, 41):
            f.write(call(i, "store_append_note", {"nodeId": "3", "body": f"{who}-note-{i}"}) + "\n")
        f.write(call(41, "store_write_document", {"id": "doc", "text": f"{who}-doc", "version": 1}) + "\n")
with open(f"{tmp}/in-read.jsonl", "w") as f:
    f.write(call(1, "store_list_notes", {"nodeId": "3"}) + "\n")
    f.write(call(2, "store_read_document", {"id": "doc"}) + "\n")
PY

# A shim whose daemon is not running must write nothing, and must say where the daemon's home is and how to start it.
orphan="$tmp/orphan"; mkdir -p "$orphan"
python3 -I - "$orphan" "$store" <<'PY' || { echo "FAIL: could not set up a shim with no daemon"; exit 1; }
import json, socket, sys
orphan, store = sys.argv[1], sys.argv[2]
s = socket.socket(); s.bind(("127.0.0.1", 0)); port = s.getsockname()[1]; s.close()  # a loopback port nothing listens on
with open(f"{orphan}/config.json", "w") as f: f.write(json.dumps({"port": port}))
with open(f"{orphan}/token", "w") as f: f.write("no-daemon-token\n")
call = {"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "store_append_note", "arguments": {"store": {"kind": "files", "dir": store}, "nodeId": "3", "body": "orphan-note"}}}
with open(f"{orphan}/in.jsonl", "w") as f: f.write(json.dumps(call) + "\n")
PY
CKSTACK_DAEMON_HOME="$orphan" bun "$scripts/store-mcp.ts" < "$orphan/in.jsonl" > "$tmp/out-orphan.jsonl" 2>/dev/null \
  || { echo "FAIL: the shim with no daemon exited with an error"; exit 1; }

# Both shims run at once, against the same daemon.
pids=()
for who in A B; do
  CKSTACK_DAEMON_HOME="$home" bun "$scripts/store-mcp.ts" < "$tmp/in-$who.jsonl" > "$tmp/out-$who.jsonl" 2> "$tmp/err-$who.log" &
  pids+=($!)
done
rc=0
for pid in "${pids[@]}"; do wait "$pid" || rc=1; done
[ "$rc" = 0 ] || { echo "FAIL: a shim exited with an error"; cat "$tmp"/err-*.log; exit 1; }
CKSTACK_DAEMON_HOME="$home" bun "$scripts/store-mcp.ts" < "$tmp/in-read.jsonl" > "$tmp/read.jsonl" 2> "$tmp/err-read.log" \
  || { echo "FAIL: the read shim failed"; cat "$tmp/err-read.log"; exit 1; }

python3 -I - "$tmp" "$orphan" <<'PY' || { echo "FAIL: the writes the shims reported do not match the store"; exit 1; }
import json, sys
tmp, ORPHAN = sys.argv[1], sys.argv[2]
def replies(name):
    rows = {}
    with open(f"{tmp}/{name}") as f:
        for line in f:
            if line.strip():
                m = json.loads(line)
                rows[m["id"]] = m
    return rows
def outcome(m):
    if "error" in m:
        return False, m["error"]["message"]
    if m["result"].get("isError"):
        return False, m["result"]["content"][0]["text"]
    return True, m["result"]["content"][0]["text"]

problems = []
applied_notes, failed_notes, applied_docs, failed_docs = set(), set(), [], []
for who in ("A", "B"):
    rows = replies(f"out-{who}.jsonl")
    if sorted(rows) != list(range(1, 42)):
        problems.append(f"shim {who} answered {len(rows)} of its 41 requests")
        continue
    for i in range(1, 41):
        ok, _ = outcome(rows[i])
        (applied_notes if ok else failed_notes).add(f"{who}-note-{i}")
    ok, _ = outcome(rows[41])
    (applied_docs if ok else failed_docs).append(f"{who}-doc")

orphan_reply = replies("out-orphan.jsonl").get(1)
failed_notes.add("orphan-note")  # a shim with no daemon must not have written its note
if orphan_reply is None:
    problems.append("the shim with no daemon answered nothing")
else:
    ok, text = outcome(orphan_reply)
    if ok or ORPHAN not in text or "store-daemon.ts" not in text:
        problems.append(f"the shim with no daemon did not refuse the write, naming its home and start command: {text}")

ok1, listed = outcome(replies("read.jsonl")[1])
ok2, doc = outcome(replies("read.jsonl")[2])
if not ok1 or not ok2:
    problems.append(f"the store could not be read back: {listed if not ok1 else doc}")
else:
    listed = json.loads(listed)
    doc = json.loads(doc)
    if listed.get("complete") is not True:
        problems.append("the notes list of the store is not complete")
    bodies = {n["body"] for n in listed["notes"]}
    missing = applied_notes - bodies
    if missing:
        problems.append(f"applied but not in the store: {sorted(missing)[:5]}")
    unexpected = failed_notes & bodies
    if unexpected:
        problems.append(f"reported failed but in the store: {sorted(unexpected)[:5]}")
    if len(applied_docs) != 1:
        problems.append(f"the document write applied {len(applied_docs)} times, expected once")
    elif doc.get("text") != f"{applied_docs[0]}" or doc.get("version") != 2:
        problems.append(f"the document holds {doc.get('text')!r} at version {doc.get('version')}, expected {applied_docs[0]!r} at version 2")

if problems:
    print("FAIL: " + "; ".join(problems))
    sys.exit(1)
print(f"store concurrency: two shims on one daemon: {len(applied_notes)} of 80 appends applied, all in the store; "
      f"no failed append is; the document holds {applied_docs[0]!r} at version 2; a shim with no daemon wrote nothing")
PY
