#!/usr/bin/env bash
# Runs the store-neutral validator against a files store fixture, with no service behind it.
# Exits 0 only if the clean fixture passes and each seeded defect is caught with exit 1.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
validator="$here/validate-run.js"
work="$(mktemp -d)"
SERVER_PID=""
trap '[ -n "$SERVER_PID" ] && kill "$SERVER_PID" 2>/dev/null; rm -rf "$work"' EXIT

build() { # build <dir> — a complete study: root, charter, ledger, one decision, report, map, report doc
  local d="$1"
  mkdir -p "$d/notes" "$d/documents"
  cat > "$d/nodes.json" <<'JSON'
[
  {"id":"1","title":"[STUDY] fixture study","parent":null,"body":""},
  {"id":"2","title":"[CHARTER] fixture","parent":"1","body":""},
  {"id":"3","title":"[LEDGER] Facts","parent":"1","body":""},
  {"id":"4","title":"[D1] Which store should hold the study?","parent":"1","body":""},
  {"id":"5","title":"[REPORT] fixture","parent":"1","body":""}
]
JSON
  printf '%s\n' '{"id":"3-1","body":"**F1.1** The store is a directory.","replyTo":null}' \
                '{"id":"3-2","body":"**F1.2** Validation needs no service.","replyTo":null}' > "$d/notes/3.jsonl"
  printf '%s\n' '{"id":"4-1","body":"[LEDGER] pointer: the facts are on [LEDGER] Facts.","replyTo":null}' > "$d/notes/4.jsonl"
  cat > "$d/documents/10.json" <<'JSON'
{"id":"10","title":"Study map — fixture","parent":null,"version":1,"text":"# Study map\n\nFacts F1.1 and F1.2 are on the ledger.\n\n## Decision register\n\n| ID | Question | Outcome | Status | Basis |\n|---|---|---|---|---|\n| D1 | Which store should hold the study? | a directory | accepted | F1.1 |\n"}
JSON
  cat > "$d/documents/11.json" <<'JSON'
{"id":"11","title":"Report — fixture","parent":"10","version":1,"text":"The validator needs no service (F1.2).\n"}
JSON
}

expect() { # expect <label> <want-exit> <dir> [extra args...]
  local label="$1" want="$2" dir="$3"; shift 3
  node "$validator" --store files --store-dir "$dir" --root 1 --map-doc 10 "$@" >"$work/out" 2>&1
  local got=$?
  if [ "$got" -ne "$want" ]; then
    echo "FAIL $label: exit $got, wanted $want"; cat "$work/out"; exit 1
  fi
  echo "ok   $label (exit $got)"
}

clean="$work/clean"; build "$clean"
expect "clean fixture passes" 0 "$clean"

cite="$work/cite"; build "$cite"
cat > "$cite/documents/11.json" <<'JSON'
{"id":"11","title":"Report — fixture","parent":"10","version":1,"text":"The validator needs no service (F1.2) and F9.9 settles it.\n"}
JSON
expect "report citing an absent fact is caught" 1 "$cite"

reg="$work/register"; build "$reg"
cat > "$reg/documents/10.json" <<'JSON'
{"id":"10","title":"Study map — fixture","parent":null,"version":1,"text":"# Study map\n\nFacts F1.1 and F1.2 are on the ledger.\n\n## Decision register\n\n| ID | Question | Outcome | Status | Basis |\n|---|---|---|---|---|\n"}
JSON
expect "decision missing from the register is caught" 1 "$reg"

ptr="$work/pointer"; build "$ptr"
printf '' > "$ptr/notes/4.jsonl"
expect "decision without a ledger pointer is caught" 1 "$ptr"

# Quote gate (--quotes). A local server stands in for the cited sources, so no network is needed.
www="$work/www"; mkdir -p "$www"
python3 - "$www" <<'PY'
import sys, pathlib
words = " ".join(f"filler{i} text" for i in range(400))
page = f"<html><body><p>The validator needs no service at all. {words}</p>" \
       "<p>The gate reads the ledger&#8217;s quotes.</p></body></html>"
pathlib.Path(sys.argv[1], "page.html").write_text(page, encoding="utf-8")
PY
PORT=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')
python3 -m http.server "$PORT" --bind 127.0.0.1 --directory "$www" >/dev/null 2>&1 &
SERVER_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do curl -s -o /dev/null "http://127.0.0.1:$PORT/page.html" && break; sleep 0.3; done

qs="$work/quotes"; build "$qs"
python3 - "$qs/notes/3.jsonl" "$PORT" <<'PY'
import json, sys
path, port = sys.argv[1], sys.argv[2]
base = f"http://127.0.0.1:{port}"
facts = [
  ("F1.3", f"- **Sources:** {base}/page.html\n- **Quote:** \"the validator needs no service at all\""),
  ("F1.4", f"- **Sources:** {base}/page.html\n- **Quote:** \"the validator needs a service\""),
  ("F1.5", f"- **Sources:** {base}/page.html\n- **Quote:** \"the gate reads the ledger's notes\"\n- **Quote check:** accepted — fixture: a deliberately absent quote, triaged to exercise the accepted path"),
  ("F1.6", f"- **Sources:** {base}/gone.html\n- **Quote:** \"anything at all\""),
  ("F1.7", "- **Sources:** http://127.0.0.1:9/unreachable\n- **Quote:** \"anything at all\""),
  ("F1.8", f"- **Sources:** {base}/page.html\n- **Quote:** \"the gate reads the ledger's quotes\""),
]
lines = [json.dumps({"id": f"3-{n}", "body": f"**{fid}** fixture fact\n{tail}", "replyTo": None})
         for n, (fid, tail) in enumerate(facts, start=10)]
with open(path, "a", encoding="utf-8") as fh:
    fh.write("\n".join(lines) + "\n")
PY

qexpect() { # qexpect <label> <want-exit> <dir>
  local label="$1" want="$2" dir="$3"
  node "$validator" --store files --store-dir "$dir" --root 1 --map-doc 10 --quotes >"$work/qout" 2>&1
  local got=$?
  if [ "$got" -ne "$want" ]; then echo "FAIL $label: exit $got, wanted $want"; cat "$work/qout"; exit 1; fi
  echo "ok   $label (exit $got)"
}
# Expected: F1.4 (quote absent) and F1.6 (gone) are defects; F1.5 is accepted after triage; F1.7 is
# unreachable and so only a note. Dropping the two defects must leave exit 0.
node "$validator" --store files --store-dir "$qs" --root 1 --map-doc 10 --quotes >"$work/qout" 2>&1
got=$?
if [ "$got" -ne 1 ]; then echo "FAIL quote gate: exit $got, wanted 1"; cat "$work/qout"; exit 1; fi
for want in "DEFECT: quote for F1.4" "DEFECT: quote for F1.6" "F1.5 quote accepted after triage" "F1.7 quote not checked" "quote check: 2 verified, 1 accepted"; do
  grep -q "$want" "$work/qout" || { echo "FAIL quote gate: missing '$want'"; cat "$work/qout"; exit 1; }
done
if grep -q "DEFECT: quote for F1.[3578]" "$work/qout"; then echo "FAIL quote gate: a verified, accepted or unreachable quote was a defect"; cat "$work/qout"; exit 1; fi
echo "ok   quote gate: F1.4 and F1.6 are defects; F1.5 accepted; F1.7 unreachable is a note; F1.8 verifies through entity decoding (exit 1)"

# Without the seeded defects the same fixture passes, so the gate is what failed it.
python3 - "$qs/notes/3.jsonl" <<'PY'
import json, sys
path = sys.argv[1]
keep = []
for line in open(path, encoding="utf-8"):
    row = json.loads(line)
    if "F1.4" not in row["body"] and "F1.6" not in row["body"]:
        keep.append(line)
open(path, "w", encoding="utf-8").writelines(keep)
PY
qexpect "quote gate passes once the defective quotes are removed" 0 "$qs"

# Pointer check. A sentence that calls an issue current must name a live node; a wrong pointer is
# retired by a reply that says it is superseded, not by editing the comment.
pw="$work/pointer-current"; build "$pw"
printf '%s\n' '{"id":"3-3","body":"POINTER: the current verdict study is issue 999.","replyTo":null}' >> "$pw/notes/3.jsonl"
expect "a current pointer to a missing issue is caught" 1 "$pw"
printf '%s\n' '{"id":"3-4","body":"Supersedes 3-3: the current verdict study is issue 3, which is live.","replyTo":"3-3"}' >> "$pw/notes/3.jsonl"
expect "a superseding reply retires the wrong pointer" 0 "$pw"

echo "files-store conformance: all checks passed"
