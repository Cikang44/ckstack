#!/usr/bin/env bash
# Oracle for FR-020 (APIPE): build-index.js regenerates only the marked block of the study index from the study
# roots and their maps, refuses an index with no markers, keeps hand text outside the markers, and leaves a
# checker-clean index that check-study.js accepts.
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
store="$here/skills/store-contract/scripts/study-store.js"
check="$here/skills/store-contract/scripts/check-study.js"
build="$here/skills/store-contract/scripts/build-index.js"
tmp="$(mktemp -d)"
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
 {"id":"10","title":"Study map — fixture one","parent":null,"text":"The map of APIPE-50."},
 {"id":"12","title":"Study map — fixture two","parent":null,"text":"Register for APIPE-60."},
 {"id":"11","title":"Study index — fixture","parent":null,"text":"Hand intro: kept.\n\n<!-- index:start -->\n| Study | Root | Ledger | Map | State |\n|---|---|---|---|---|\n| old | APIPE-23 | not found | not found | stale |\n<!-- index:end -->\n\nHand footer: kept.\n"}],
 "notes":[]}'

mutate() { node -e 'const s=JSON.parse(process.argv[1]); eval(process.argv[2]); process.stdout.write(JSON.stringify(s));' "$base" "$1"; }

# seed <name> <study-json> -> prints the store directory
seed() {
  local dir="$tmp/store-$1"
  printf '%s' "$2" > "$tmp/seed-$1.json"
  node "$store" --seed "$dir" "$tmp/seed-$1.json" >/dev/null || { echo "seed failed: $1"; exit 1; }
  echo "$dir"
}

# doc_text <dir> <doc id> -> the text of the document, read through the store
doc_text() {
  node --input-type=module -e "
    import { openStore } from '$here/skills/store-contract/scripts/study-store.js';
    const s = await openStore({ kind: 'files', dir: '$1' });
    process.stdout.write((await s.readDocument('$2')).text);"
}

fail() { echo "FAIL $1"; [ -n "${2:-}" ] && cat "$2"; exit 1; }

# 1. Print mode: the block names both roots by identifier, names their maps, and drops the stale APIPE-23 row.
dir="$(seed print "$base")"
node "$build" --store files --store-dir "$dir" --print >"$tmp/print" 2>"$tmp/print.err" || fail "print exits 0" "$tmp/print.err"
grep -q '| APIPE-50 |' "$tmp/print" || fail "print has a row for APIPE-50" "$tmp/print"
grep -q '| APIPE-60 |' "$tmp/print" || fail "print has a row for APIPE-60" "$tmp/print"
grep -q 'doc 10' "$tmp/print" || fail "APIPE-50 row names its map doc 10" "$tmp/print"
grep -q 'doc 12' "$tmp/print" || fail "APIPE-60 row names its map doc 12 (found by identifier)" "$tmp/print"
grep -q 'APIPE-23' "$tmp/print" && fail "print drops the stale APIPE-23 row" "$tmp/print"
echo "ok   print: one row per root, maps named, stale row dropped"

# 2. Write mode, before: the checker reports the stale row, because the index is not yet regenerated.
dir="$(seed write "$base")"
node "$check" --store files --store-dir "$dir" >"$tmp/before" 2>&1
[ "$?" -eq 1 ] || fail "before the write the checker reports the stale row (exit 1)" "$tmp/before"
grep -q 'APIPE-23 names no study root' "$tmp/before" || fail "before the write: the stale APIPE-23 row is named" "$tmp/before"

# 3. Write mode: regenerates the block, keeps hand text outside it, and the checker then passes.
node "$build" --store files --store-dir "$dir" --write 11 >"$tmp/w" 2>&1 || fail "write exits 0" "$tmp/w"
node "$check" --store files --store-dir "$dir" >"$tmp/after" 2>&1 || fail "after the write the checker passes (exit 0)" "$tmp/after"
text="$(doc_text "$dir" 11)"
printf '%s' "$text" | grep -q 'Hand intro: kept.' || fail "hand intro outside the markers is kept"
printf '%s' "$text" | grep -q 'Hand footer: kept.' || fail "hand footer outside the markers is kept"
printf '%s' "$text" | grep -q 'APIPE-23' && fail "the stale APIPE-23 row is gone from the index"
echo "ok   write: block regenerated, hand text kept, checker passes after the write"

# 4. A second write with nothing changed reports unchanged and writes nothing more.
node "$build" --store files --store-dir "$dir" --write 11 >"$tmp/w2" 2>&1 || fail "second write exits 0" "$tmp/w2"
grep -q 'unchanged' "$tmp/w2" || fail "a second write with no change reports unchanged" "$tmp/w2"
echo "ok   write again: unchanged"

# 5. An index with no markers is refused: exit 2, and the document is not touched.
nomark="$(mutate 's.documents[2].text="Hand text only, no markers."')"
dir="$(seed nomark "$nomark")"
node "$build" --store files --store-dir "$dir" --write 11 >"$tmp/nm" 2>&1
[ "$?" -eq 2 ] || fail "an index with no markers exits 2" "$tmp/nm"
[ "$(doc_text "$dir" 11)" = "Hand text only, no markers." ] || fail "an index with no markers is not written"
echo "ok   no markers: refused (exit 2), document untouched"

# 6. A state file supplies the State column; a root with no entry says not recorded.
echo '{"APIPE-50":"complete; D1 accepted"}' > "$tmp/states.json"
dir="$(seed states "$base")"
node "$build" --store files --store-dir "$dir" --print --states "$tmp/states.json" >"$tmp/st" 2>&1 || fail "print with a state file exits 0" "$tmp/st"
grep -q 'complete; D1 accepted' "$tmp/st" || fail "the state file fills the State column for APIPE-50" "$tmp/st"
grep -q 'not recorded' "$tmp/st" || fail "a root with no state entry says not recorded" "$tmp/st"
echo "ok   states: from the file, or not recorded"

# 7. A map is attributed by identifier or exact title only. A bare numeric id in prose is not a mention.
dir="$(seed bareid "$(mutate 's.documents[0].text="Covers item 1 and 2025 figures."')")"
node "$build" --store files --store-dir "$dir" --print >"$tmp/bare" 2>&1 || fail "print with a bare-id map exits 0" "$tmp/bare"
grep -q '| APIPE-50 | APIPE-52 | not found |' "$tmp/bare" || fail "a map that shares only the bare id 1 is not listed for APIPE-50" "$tmp/bare"
echo "ok   bare id: a map that only mentions the id is not this root's map"

# 8. Reports are listed with their map: a [REPORT] child node, and a Report document whose parent is the map.
rep="$(mutate 's.nodes.push({"id":"7","identifier":"APIPE-70","title":"[REPORT] fixture one","parent":"1","labels":[],"body":""}); s.documents.push({"id":"13","title":"Report — fixture one","parent":"10","text":"The report of APIPE-50."})')"
dir="$(seed report "$rep")"
node "$build" --store files --store-dir "$dir" --print >"$tmp/rep" 2>&1 || fail "print with reports exits 0" "$tmp/rep"
grep -q '| APIPE-50 | APIPE-52 | doc 10; report doc 13; report APIPE-70 |' "$tmp/rep" || fail "APIPE-50 row lists its map, its report document and its report node" "$tmp/rep"
echo "ok   reports: listed beside the map"

# 9. Store errors exit 2 with a message, never a stack trace; a flag is not taken as the document id.
dir="$(seed errs "$base")"
node "$build" --store files --store-dir "$dir" --write 999 >"$tmp/e1" 2>&1
[ "$?" -eq 2 ] || fail "a missing document id exits 2" "$tmp/e1"
grep -q 'at ' "$tmp/e1" && fail "a missing document id prints no stack trace" "$tmp/e1"
node "$build" --store files --store-dir "$dir" --write --print >"$tmp/e2" 2>&1
[ "$?" -eq 2 ] || fail "--write followed by a flag exits 2" "$tmp/e2"
echo "ok   errors: exit 2, no stack trace, flag is not an id"

# 10. A map is attributed by its title first. A map titled for one root but citing another in its text is not the other's map.
tm="$(mutate 's.documents[0].title="Study map: [STUDY] fixture one"; s.documents[0].text="Reading order; cites APIPE-60 for comparison."; s.documents[1].text="Register for APIPE-62 only."')"
dir="$(seed titled "$tm")"
node "$build" --store files --store-dir "$dir" --print >"$tmp/titled" 2>&1 || fail "print with a titled map exits 0" "$tmp/titled"
grep -q '| APIPE-50 | APIPE-52 | doc 10 |' "$tmp/titled" || fail "a map titled for APIPE-50 is listed for APIPE-50 even though its text cites APIPE-60" "$tmp/titled"
grep -q '| APIPE-60 | APIPE-62 | doc 10' "$tmp/titled" && fail "a map titled for APIPE-50 is not listed for APIPE-60" "$tmp/titled"
echo "ok   titled map: attributed by its title, not by a citation in its text"

echo "build-index: all cases pass"
