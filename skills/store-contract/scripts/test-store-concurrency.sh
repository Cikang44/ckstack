#!/usr/bin/env bash
# Oracle for FR-105 (S-005): two stdio store servers share one files store. Each server appends forty
# notes and writes the same document once, at the same time as the other. Every write a server reports as applied is in
# the store, no write it reports as failed is in the store, and the document holds the text of the applied write at one version.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd)"
scripts="$here/skills/store-contract/scripts"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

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

# Both servers run at once.
pids=()
for who in A B; do
  bun "$scripts/store-mcp.ts" < "$tmp/in-$who.jsonl" > "$tmp/out-$who.jsonl" 2> "$tmp/err-$who.log" &
  pids+=($!)
done
rc=0
for pid in "${pids[@]}"; do wait "$pid" || rc=1; done
[ "$rc" = 0 ] || { echo "FAIL: a server exited with an error"; cat "$tmp"/err-*.log; exit 1; }
bun "$scripts/store-mcp.ts" < "$tmp/in-read.jsonl" > "$tmp/read.jsonl" 2> "$tmp/err-read.log" \
  || { echo "FAIL: the read server failed"; cat "$tmp/err-read.log"; exit 1; }

python3 -I - "$tmp" <<'PY' || { echo "FAIL: the writes the servers reported do not match the store"; exit 1; }
import json, sys
tmp = sys.argv[1]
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
        problems.append(f"server {who} answered {len(rows)} of its 41 requests")
        continue
    for i in range(1, 41):
        ok, _ = outcome(rows[i])
        (applied_notes if ok else failed_notes).add(f"{who}-note-{i}")
    ok, _ = outcome(rows[41])
    (applied_docs if ok else failed_docs).append(f"{who}-doc")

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
print(f"store concurrency: two servers on one store: {len(applied_notes)} of 80 appends applied, all in the store; "
      f"no failed append is; the document holds {applied_docs[0]!r} at version 2")
PY
