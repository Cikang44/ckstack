#!/usr/bin/env bash
# Oracle for FR-020 (APIPE): build-index.ts regenerates only the marked block of the study index from the study
# roots and their maps, refuses an index with no markers, keeps hand text outside the markers, and leaves a
# checker-clean index that check-study.ts accepts.
set -u
here="$(cd "$(dirname "$0")/.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
store="$here/skills/store-contract/scripts/study-store.ts"
check="$here/skills/store-contract/scripts/check-study.ts"
build="$here/skills/store-contract/scripts/build-index.ts"
tmp="$(tmpdir)"
trap 'rm -rf "$tmp"' EXIT

# Two complete studies (charter with body, ledger, map naming the root) and a hand-written index that still holds a
# row for APIPE-23, which is not a root. The index block sits between markers; hand text sits outside them.
base='{"nodes":[
 {"id":"1","identifier":"APIPE-50","title":"[STUDY] fixture one","parent":null,"labels":[],"body":"root"},
 {"id":"2","identifier":"APIPE-51","title":"[CHARTER] fixture one","parent":"1","labels":[],"body":"Question: does the index hold?"},
 {"id":"3","identifier":"APIPE-52","title":"[LEDGER] Facts","parent":"1","labels":[],"body":""},
 {"id":"4","identifier":"APIPE-60","title":"[STUDY] fixture two","parent":null,"labels":[],"body":"root"},
 {"id":"5","identifier":"APIPE-61","title":"[CHARTER] fixture two","parent":"4","labels":[],"body":"Question: is the map found by identifier?"},
 {"id":"6","identifier":"APIPE-62","title":"[LEDGER] Facts","parent":"4","labels":[],"body":""}],
 "documents":[
 {"id":"10","title":"fixture one","parent":"11","text":"The map of APIPE-50."},
 {"id":"12","title":"fixture two","parent":"11","text":"Register for APIPE-60."},
 {"id":"11","title":"Study index — fixture","parent":null,"text":"Hand intro: kept.\n\n<!-- index:start -->\n| Study | Root | Ledger | Map | State |\n|---|---|---|---|---|\n| old | APIPE-23 | not found | not found | stale |\n<!-- index:end -->\n\nHand footer: kept.\n"}],
 "notes":[]}'

mutate() { bun_eval 'const s=JSON.parse(argv[0]); eval(argv[1]); process.stdout.write(JSON.stringify(s));' "$base" "$1"; }

# seed <name> <study-json> -> prints the store directory
seed() {
  local dir="$tmp/store-$1"
  printf '%s' "$2" > "$tmp/seed-$1.json"
  bun "$store" --seed "$dir" "$tmp/seed-$1.json" >/dev/null || { echo "seed failed: $1"; exit 1; }
  echo "$dir"
}

# doc_text <dir> <doc id> -> the text of the document, read through the store
doc_text() {
  bun --input-type=module -e "
    import { openStore } from '$here/skills/store-contract/scripts/study-store.ts';
    const s = await openStore({ kind: 'files', dir: '$1' });
    process.stdout.write((await s.readDocument('$2')).text);"
}

fail() { echo "FAIL $1"; [ -n "${2:-}" ] && cat "$2"; exit 1; }

# 1. Print mode: the block names both roots by identifier, names their maps, and drops the stale APIPE-23 row.
dir="$(seed print "$base")"
bun "$build" --store files --store-dir "$dir" --print >"$tmp/print" 2>"$tmp/print.err" || fail "print exits 0" "$tmp/print.err"
grep -q '| APIPE-50 |' "$tmp/print" || fail "print has a row for APIPE-50" "$tmp/print"
grep -q '| APIPE-60 |' "$tmp/print" || fail "print has a row for APIPE-60" "$tmp/print"
grep -q 'doc 10' "$tmp/print" || fail "APIPE-50 row names its map doc 10" "$tmp/print"
grep -q 'doc 12' "$tmp/print" || fail "APIPE-60 row names its map doc 12 (found by identifier)" "$tmp/print"
grep -q 'APIPE-23' "$tmp/print" && fail "print drops the stale APIPE-23 row" "$tmp/print"
echo "ok   print: one row per root, maps named, stale row dropped"

# 2. Write mode, before: the checker reports the stale row, because the index is not yet regenerated.
dir="$(seed write "$base")"
bun "$check" --store files --store-dir "$dir" >"$tmp/before" 2>&1
[ "$?" -eq 1 ] || fail "before the write the checker reports the stale row (exit 1)" "$tmp/before"
grep -q 'APIPE-23 names no study root' "$tmp/before" || fail "before the write: the stale APIPE-23 row is named" "$tmp/before"

# 3. Write mode: regenerates the block, keeps hand text outside it, and the checker then passes.
bun "$build" --store files --store-dir "$dir" --write 11 >"$tmp/w" 2>&1 || fail "write exits 0" "$tmp/w"
bun "$check" --store files --store-dir "$dir" >"$tmp/after" 2>&1 || fail "after the write the checker passes (exit 0)" "$tmp/after"
text="$(doc_text "$dir" 11)"
printf '%s' "$text" | grep -q 'Hand intro: kept.' || fail "hand intro outside the markers is kept"
printf '%s' "$text" | grep -q 'Hand footer: kept.' || fail "hand footer outside the markers is kept"
printf '%s' "$text" | grep -q 'APIPE-23' && fail "the stale APIPE-23 row is gone from the index"
echo "ok   write: block regenerated, hand text kept, checker passes after the write"

# 4. A second write with nothing changed reports unchanged and writes nothing more.
bun "$build" --store files --store-dir "$dir" --write 11 >"$tmp/w2" 2>&1 || fail "second write exits 0" "$tmp/w2"
grep -q 'unchanged' "$tmp/w2" || fail "a second write with no change reports unchanged" "$tmp/w2"
echo "ok   write again: unchanged"

# 5. An index with no markers is refused: exit 2, and the document is not touched.
nomark="$(mutate 's.documents[2].text="Hand text only, no markers."')"
dir="$(seed nomark "$nomark")"
bun "$build" --store files --store-dir "$dir" --write 11 >"$tmp/nm" 2>&1
[ "$?" -eq 2 ] || fail "an index with no markers exits 2" "$tmp/nm"
[ "$(doc_text "$dir" 11)" = "Hand text only, no markers." ] || fail "an index with no markers is not written"
echo "ok   no markers: refused (exit 2), document untouched"

# 6. A state file supplies the State column; a root with no entry says not recorded.
echo '{"APIPE-50":"complete; D1 accepted"}' > "$tmp/states.json"
dir="$(seed states "$base")"
bun "$build" --store files --store-dir "$dir" --print --states "$tmp/states.json" >"$tmp/st" 2>&1 || fail "print with a state file exits 0" "$tmp/st"
grep -q 'complete; D1 accepted' "$tmp/st" || fail "the state file fills the State column for APIPE-50" "$tmp/st"
grep -q 'not recorded' "$tmp/st" || fail "a root with no state entry says not recorded" "$tmp/st"
echo "ok   states: from the file, or not recorded"

# 7. A map is a child of the study index. A map that is not under the index is not listed for its study.
orph="$(mutate 's.documents[0].parent=null')"
dir="$(seed bareid "$orph")"
bun "$build" --store files --store-dir "$dir" --print >"$tmp/bare" 2>&1 || fail "print with an orphan map exits 0" "$tmp/bare"
grep -q '| APIPE-50 | APIPE-52 | not found |' "$tmp/bare" || fail "a map not under the index is not listed for APIPE-50" "$tmp/bare"
echo "ok   orphan map: not listed for its study"

# 8. Reports are listed with their map: a [REPORT] child node, and a Report document whose parent is the map.
rep="$(mutate 's.nodes.push({"id":"7","identifier":"APIPE-70","title":"[REPORT] fixture one","parent":"1","labels":[],"body":""}); s.documents.push({"id":"13","title":"Report — fixture one","parent":"10","text":"The report of APIPE-50."})')"
dir="$(seed report "$rep")"
bun "$build" --store files --store-dir "$dir" --print >"$tmp/rep" 2>&1 || fail "print with reports exits 0" "$tmp/rep"
grep -q '| APIPE-50 | APIPE-52 | doc 10; report doc 13; report APIPE-70 |' "$tmp/rep" || fail "APIPE-50 row lists its map, its report document and its report node" "$tmp/rep"
echo "ok   reports: listed beside the map"

# 9. Store errors exit 2 with a message, never a stack trace; a flag is not taken as the document id.
dir="$(seed errs "$base")"
bun "$build" --store files --store-dir "$dir" --write 999 >"$tmp/e1" 2>&1
[ "$?" -eq 2 ] || fail "a missing document id exits 2" "$tmp/e1"
grep -q 'at ' "$tmp/e1" && fail "a missing document id prints no stack trace" "$tmp/e1"
bun "$build" --store files --store-dir "$dir" --write --print >"$tmp/e2" 2>&1
[ "$?" -eq 2 ] || fail "--write followed by a flag exits 2" "$tmp/e2"
echo "ok   errors: exit 2, no stack trace, flag is not an id"

# 10. A map is its study's by its title, under the index. Its text does not decide which study it is.
tm="$(mutate 's.documents[0].title="fixture two"; s.documents[0].text="Cites APIPE-50 for comparison."; s.documents[1].title="fixture three"')"
dir="$(seed titled "$tm")"
bun "$build" --store files --store-dir "$dir" --print >"$tmp/titled" 2>&1 || fail "print with a titled map exits 0" "$tmp/titled"
grep -q '| APIPE-60 | APIPE-62 | doc 10 |' "$tmp/titled" || fail "a map titled with study two's name is listed for APIPE-60" "$tmp/titled"
grep -q '| APIPE-50 | APIPE-52 | not found |' "$tmp/titled" || fail "a map that cites APIPE-50 in its text is not listed for APIPE-50" "$tmp/titled"
echo "ok   titled map: attributed by its name under the index, not by its text"

# 11. A nested study is listed under its own name, with its map under the parent's map (FR-023).
nest="$(mutate 's.nodes.push({id:"7",identifier:"APIPE-70",title:"[STUDY] fixture three",parent:"1",labels:[],body:"child"},{id:"8",identifier:"APIPE-72",title:"[LEDGER] Facts",parent:"7",labels:[],body:""}); s.documents.push({id:"13",title:"fixture three",parent:"10",text:"nested"})')"
dir="$(seed nested "$nest")"
bun "$build" --store files --store-dir "$dir" --print >"$tmp/nested" 2>&1 || fail "print with a nested study exits 0" "$tmp/nested"
grep -q '| fixture three | APIPE-70 | APIPE-72 | doc 13 |' "$tmp/nested" || fail "a nested study is listed with its ledger and its map under the parent's map" "$tmp/nested"
echo "ok   nested: listed with its map under the parent study"

echo "build-index: all cases pass"
