#!/usr/bin/env bash
# Oracle for FR-015 slice 2: the store MCP server takes the store on each call. A call without a store is refused;
# a call with a files store reads and writes it, and the reply names the store.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
store="$root/skills/evidence-study/scripts/study-store.js"
server="$root/skills/evidence-study/scripts/store-mcp.js"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
node "$store" --seed "$tmp/store" <(echo '{"nodes":[{"id":"1","title":"[LEDGER] Facts","parent":null,"labels":[],"body":""}],"notes":[{"nodeId":"1","id":"1-1","body":"**F1.1** per-call store","replyTo":null}],"documents":[]}') >/dev/null || { echo "seed failed"; exit 1; }
out="$(printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"store_list_notes","arguments":{"nodeId":"1"}}}' \
  "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/call\",\"params\":{\"name\":\"store_list_notes\",\"arguments\":{\"nodeId\":\"1\",\"store\":{\"kind\":\"files\",\"dir\":\"$tmp/store\"}}}}" \
  | env -u STUDY_STORE_KIND -u STUDY_STORE_DIR node "$server")"
printf '%s\n' "$out" > "$tmp/out.jsonl"
python3 - "$tmp/out.jsonl" <<'PY' || { echo "FAIL: per-call store responses"; cat "$tmp/out.jsonl"; exit 1; }
import json, sys
rows = {json.loads(l)["id"]: json.loads(l) for l in open(sys.argv[1]) if l.strip()}
r1 = rows[1]["result"]
assert r1.get("isError") is True and "choose a store" in r1["content"][0]["text"], r1
r2 = rows[2]["result"]
assert not r2.get("isError"), r2
notes = json.loads(r2["content"][0]["text"])["notes"]
assert notes and "per-call store" in notes[0]["body"], notes
assert any("store: files" in c["text"] for c in r2["content"][1:]), r2["content"]
print("MCP store per call: a call without a store is refused; a call with one reads it and names it")
PY
