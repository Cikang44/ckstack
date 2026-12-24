#!/usr/bin/env bash
# Runs the store-neutral validator against a files store fixture, with no service behind it.
# The fixtures are seeded through the store itself (study-store.js --seed), so the test exercises the
# Markdown and SQLite adapter, not a hand-written layout. Exits 0 only if the clean fixture passes and
# each seeded defect is caught with exit 1.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
validator="$here/validate-run.js"
store="$here/../../store-contract/scripts/study-store.ts"
work="$(mktemp -d)"
SERVER_PID=""
trap '[ -n "$SERVER_PID" ] && kill "$SERVER_PID" 2>/dev/null; rm -rf "$work"' EXIT

# seedgen.py OUT [PATCH]: the base fixture as a seed for study-store.js. PATCH (JSON) may set doc10 or
# doc11 text, drop notes by id (dropNotes), and add notes (addNotes).
cat > "$work/seedgen.py" <<'PY'
import json, sys
out = sys.argv[1]
patch = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
doc10 = ("# Study map\n\nFacts F1.1 and F1.2 are on the ledger.\n\n## Decision register\n\n"
         "| ID | Question | Outcome | Status | Basis |\n|---|---|---|---|---|\n"
         "| D1 | Which store should hold the study? | a directory | accepted | F1.1 |\n")
doc11 = "The validator needs no service (F1.2).\n"
node = lambda i, t, p: {"id": i, "title": t, "parent": p, "labels": [], "body": ""}
seed = {
  "nodes": [node("1", "[STUDY] fixture study", None), node("2", "[CHARTER] fixture", "1"),
            node("3", "[LEDGER] Facts", "1"), node("4", "[D1] Which store should hold the study?", "1"),
            node("5", "[REPORT] fixture", "1")],
  "documents": [{"id": "10", "title": "Study map — fixture", "parent": None, "version": 1, "text": doc10},
                {"id": "11", "title": "Report — fixture", "parent": "10", "version": 1, "text": doc11}],
  "notes": [{"nodeId": "3", "id": "3-1", "body": "**F1.1** The store is a directory.", "replyTo": None},
            {"nodeId": "3", "id": "3-2", "body": "**F1.2** Validation needs no service.", "replyTo": None},
            {"nodeId": "4", "id": "4-1", "body": "[LEDGER] pointer: the facts are on [LEDGER] Facts.", "replyTo": None}],
}
if "doc10" in patch: seed["documents"][0]["text"] = patch["doc10"]
if "doc11" in patch: seed["documents"][1]["text"] = patch["doc11"]
seed["notes"] = [n for n in seed["notes"] + patch.get("addNotes", []) if n["id"] not in patch.get("dropNotes", [])]
json.dump(seed, open(out, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
PY

build() { # build <dir> [patch-json]: a complete study, seeded into a new store folder
  local d="$1" patch="${2:-}"
  [ -z "$patch" ] && patch='{}'
  python3 "$work/seedgen.py" "$work/seed.json" "$patch" || { echo "FAIL: seedgen"; exit 1; }
  bun "$store" --seed "$d" "$work/seed.json" >"$work/seed.out" 2>&1 || { echo "FAIL: could not seed $d"; cat "$work/seed.out"; exit 1; }
}

expect() { # expect <label> <want-exit> <dir> [extra args...]
  local label="$1" want="$2" dir="$3"; shift 3
  bun "$validator" --store files --store-dir "$dir" --root 1 --map-doc 10 "$@" >"$work/out" 2>&1
  local got=$?
  if [ "$got" -ne "$want" ]; then
    echo "FAIL $label: exit $got, wanted $want"; cat "$work/out"; exit 1
  fi
  echo "ok   $label (exit $got)"
}

# A store with no folder is refused: the validator must not create one by accident.
none="$work/none"
bun "$validator" --store files --store-dir "$none" --root 1 >"$work/out" 2>&1
got=$?
[ "$got" -eq 2 ] && [ ! -e "$none" ] || { echo "FAIL: a missing store was not refused cleanly (exit $got)"; cat "$work/out"; exit 1; }
echo "ok   a missing store is refused, not created (exit 2)"

clean="$work/clean"; build "$clean"
expect "clean fixture passes" 0 "$clean"

cite="$work/cite"; build "$cite" '{"doc11":"The validator needs no service (F1.2) and F9.9 settles it.\n"}'
expect "report citing an absent fact is caught" 1 "$cite"

# Only fact IDs (F) are citations. A spike label or a product name with an S and digits is not a fact citation.
spike="$work/spike"; build "$spike" '{"doc11":"The validator needs no service (F1.2). The spike S3 and the product S1 are not facts.\n"}'
expect "a spike or product label with an S and digits is not a citation" 0 "$spike"

reg="$work/register"; build "$reg" '{"doc10":"# Study map\n\nFacts F1.1 and F1.2 are on the ledger.\n\n## Decision register\n\n| ID | Question | Outcome | Status | Basis |\n|---|---|---|---|---|\n"}'
expect "decision missing from the register is caught" 1 "$reg"

ptr="$work/pointer"; build "$ptr" '{"dropNotes":["4-1"]}'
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

qpatch="$(python3 - "$PORT" <<'PY'
import json, sys
base = f"http://127.0.0.1:{sys.argv[1]}"
facts = [
  ("F1.3", f"- **Sources:** {base}/page.html\n- **Quote:** \"the validator needs no service at all\""),
  ("F1.4", f"- **Sources:** {base}/page.html\n- **Quote:** \"the validator needs a service\""),
  ("F1.5", f"- **Sources:** {base}/page.html\n- **Quote:** \"the gate reads the ledger's notes\"\n- **Quote check:** accepted — fixture: a deliberately absent quote, triaged to exercise the accepted path"),
  ("F1.6", f"- **Sources:** {base}/gone.html\n- **Quote:** \"anything at all\""),
  ("F1.7", "- **Sources:** http://127.0.0.1:9/unreachable\n- **Quote:** \"anything at all\""),
  ("F1.8", f"- **Sources:** {base}/page.html\n- **Quote:** \"the gate reads the ledger's quotes\""),
]
notes = [{"nodeId": "3", "id": f"3-{n}", "body": f"**{fid}** fixture fact\n{tail}", "replyTo": None}
         for n, (fid, tail) in enumerate(facts, start=10)]
print(json.dumps({"addNotes": notes}))
PY
)"
qs="$work/quotes"; build "$qs" "$qpatch"
qexpect() { # qexpect <label> <want-exit> <dir>
  local label="$1" want="$2" dir="$3"
  bun "$validator" --store files --store-dir "$dir" --root 1 --map-doc 10 --quotes >"$work/qout" 2>&1
  local got=$?
  if [ "$got" -ne "$want" ]; then echo "FAIL $label: exit $got, wanted $want"; cat "$work/qout"; exit 1; fi
  echo "ok   $label (exit $got)"
}
# Expected: F1.4 (quote absent) and F1.6 (gone) are defects; F1.5 is accepted after triage; F1.7 is
# unreachable and so only a note. Dropping the two defects must leave exit 0.
bun "$validator" --store files --store-dir "$qs" --root 1 --map-doc 10 --quotes >"$work/qout" 2>&1
got=$?
if [ "$got" -ne 1 ]; then echo "FAIL quote gate: exit $got, wanted 1"; cat "$work/qout"; exit 1; fi
for want in "DEFECT: quote for F1.4" "DEFECT: quote for F1.6" "F1.5 quote accepted after triage" "F1.7 quote not checked" "quote check: 2 verified, 1 accepted"; do
  grep -q "$want" "$work/qout" || { echo "FAIL quote gate: missing '$want'"; cat "$work/qout"; exit 1; }
done
if grep -q "DEFECT: quote for F1.[3578]" "$work/qout"; then echo "FAIL quote gate: a verified, accepted or unreachable quote was a defect"; cat "$work/qout"; exit 1; fi
echo "ok   quote gate: F1.4 and F1.6 are defects; F1.5 accepted; F1.7 unreachable is a note; F1.8 verifies through entity decoding (exit 1)"

# Without the seeded defects the same fixture passes, so the gate is what failed it.
qclean="$work/quotes-clean"; build "$qclean" "$(python3 -c 'import json,sys; p=json.loads(sys.argv[1]); p["dropNotes"]=["3-11","3-13"]; print(json.dumps(p))' "$qpatch")"
qexpect "quote gate passes once the defective quotes are removed" 0 "$qclean"

# Pointer check. A sentence that calls an issue current must name a live node; a wrong pointer is
# retired by a reply that says it is superseded, not by editing the comment.
pw="$work/pointer-current"; build "$pw" '{"addNotes":[{"nodeId":"3","id":"3-3","body":"POINTER: the current verdict study is issue 999.","replyTo":null}]}'
expect "a current pointer to a missing issue is caught" 1 "$pw"
pw2="$work/pointer-superseded"; build "$pw2" '{"addNotes":[{"nodeId":"3","id":"3-3","body":"POINTER: the current verdict study is issue 999.","replyTo":null},{"nodeId":"3","id":"3-4","body":"Supersedes 3-3: the current verdict study is issue 3, which is live.","replyTo":"3-3"}]}'
expect "a superseding reply retires the wrong pointer" 0 "$pw2"

echo "files-store conformance: all checks passed"
