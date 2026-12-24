#!/usr/bin/env bash
# Oracle for FR-017 (APIPE-278): the study structure checker reports each seeded defect, passes a complete study,
# and writes nothing to the store it reads.
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
store="$here/skills/store-contract/scripts/study-store.ts"
check="$here/skills/store-contract/scripts/check-study.ts"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# The clean study: one root, its charter (non-empty body), ledger, map document and an index row for the root.
base='{"nodes":[
 {"id":"1","identifier":"APIPE-50","title":"[STUDY] fixture root","parent":null,"labels":[],"body":"root"},
 {"id":"2","identifier":"APIPE-51","title":"[CHARTER] fixture","parent":"1","labels":[],"body":"Question: does the checker hold?"},
 {"id":"3","identifier":"APIPE-52","title":"[LEDGER] Facts","parent":"1","labels":[],"body":""}],
 "documents":[
 {"id":"10","title":"fixture root","parent":"11","text":"The map of APIPE-50: reading order and register."},
 {"id":"11","title":"Study index","parent":null,"text":"| Study | Root | Ledger | Map |\n|---|---|---|---|\n| fixture | APIPE-50 | APIPE-52 | doc 10 |\n"}],
 "notes":[]}'

# mutate <js statements>: the clean study, changed by the statements (s is the parsed study).
# Passed in the environment: on Windows, bun -e replaces the first argument with its [eval] path.
mutate() { MUT_BASE="$base" MUT_CODE="$1" bun -e 'const s=JSON.parse(process.env.MUT_BASE); eval(process.env.MUT_CODE); process.stdout.write(JSON.stringify(s));'; }

# run <label> <want-exit> <study-json> [expected text in output]
run() {
  local label="$1" want="$2" body="$3" expect="${4:-}" dir="$tmp/s-$RANDOM"
  printf '%s' "$body" > "$tmp/seed.json"
  bun "$store" --seed "$dir" "$tmp/seed.json" >/dev/null || { echo "seed failed: $label"; exit 1; }
  bun "$check" --store files --store-dir "$dir" >"$tmp/out" 2>&1
  local got=$?
  [ "$got" -eq "$want" ] || { echo "FAIL $label: exit $got, want $want"; cat "$tmp/out"; exit 1; }
  if [ -n "$expect" ] && ! grep -qF -- "$expect" "$tmp/out"; then
    echo "FAIL $label: output does not name \"$expect\""; cat "$tmp/out"; exit 1
  fi
  echo "ok   $label (exit $got)"
}

run "a complete study passes" 0 "$base"
run "no map document is a defect" 1 "$(mutate 's.documents=s.documents.filter(d=>d.id!=="10")')" "no map for APIPE-50"
# A study map is a child of the study index, titled with its study's name (the root title without "[STUDY] ").
run "a map titled with its study's name, under the index, passes" 0 "$base"
run "a map not under the study index is no map for its root" 1 "$(mutate 's.documents[0].parent=null')" "no map for APIPE-50"
run "a map titled with the Study map prefix is a defect" 1 "$(mutate 's.documents[0].title="Study map: fixture root"')" 'uses the "Study map" prefix'
run "a map titled with another name is no map for its root" 1 "$(mutate 's.documents[0].title="fixture root (old)"')" "no map for APIPE-50"
run "a map whose text names the root but whose title does not is no map" 1 "$(mutate 's.documents[0].title="fixture page"; s.documents[0].text="Root: [STUDY] fixture root."')" "no map for APIPE-50"
run "a map's text does not decide its study" 0 "$(mutate 's.documents[0].text="Reading order; cites APIPE-60 for comparison."')"
run "a document under the index that names no study is a defect" 1 "$(mutate 's.documents.push({"id":"12","title":"A page that is not a study","parent":"11","text":""})')" 'is under the study index but names no study root'
run "no ledger is a defect" 1 "$(mutate 's.nodes=s.nodes.filter(n=>n.id!=="3")')" "no ledger for APIPE-50"
run "an empty charter with no notes is a defect" 1 "$(mutate 's.nodes[1].body=""')" "charter APIPE-51 has an empty body"
run "a root with no index row is a defect" 1 "$(mutate 's.documents[1].text="| Study | Root |\n|---|---|\n"')" "no index row for APIPE-50"
run "an index row naming no root is a defect" 1 "$(mutate 's.documents[1].text+="| ghost | APIPE-99 | | |\n"')" "index row APIPE-99 names no study root"
run "an unlabelled parentless item is a defect" 1 "$(mutate 's.nodes.push({id:"4",identifier:"APIPE-60",title:"[DEFERRED] stray",parent:null,labels:[],body:""})')" "unparented APIPE-60"
run "a parentless item labelled backlog passes" 0 "$(mutate 's.nodes.push({id:"4",identifier:"APIPE-60",title:"[DEFERRED] stray",parent:null,labels:["backlog"],body:""})')"
run "a study document citing a non-root is a defect" 1 "$(mutate 's.nodes.push({id:"4",identifier:"APIPE-60",title:"[DEFERRED] stray",parent:null,labels:["backlog"],body:""}); s.documents.push({id:"12",title:"Study — store contract (APIPE-60)",parent:null,text:""})')" "cites APIPE-60, which is not a study root"

# Read-only: the checker must leave the store's source files byte-identical. index.sqlite is the derived index,
# which the files adapter rewrites whenever a store is opened, so it is excluded; the contract says it is never
# edited by hand and is rebuilt from the Markdown.
dir="$tmp/ro"
printf '%s' "$base" > "$tmp/seed.json"
bun "$store" --seed "$dir" "$tmp/seed.json" >/dev/null || { echo "seed failed: read-only"; exit 1; }
sources() { find "$dir" -type f ! -name index.sqlite -exec sha256sum {} + | sort; }
before="$(sources)"
bun "$check" --store files --store-dir "$dir" >/dev/null 2>&1
after="$(sources)"
[ "$before" = "$after" ] || { echo "FAIL the checker changed the store's source files"; exit 1; }
echo "ok   the checker leaves the store's source files unchanged"

# Study documents hang off their map (FR-021): a Report or Appendix is a child of the study's Study map document.
under_map="$(mutate 's.documents.push({"id":"12","title":"Report — fixture","parent":"10","text":"The report of APIPE-50."})')"
run "a report under the study map passes" 0 "$under_map"
run "a report with no parent is a defect" 1 "$(mutate 's.documents.push({"id":"12","title":"Report — fixture","parent":null,"text":"No map."})')" "is not under a study map"
run "a report under a document that is not a map is a defect" 1 "$(mutate 's.documents.push({"id":"12","title":"Report — fixture","parent":"11","text":"Under the index."})')" "is not under a study map"
run "an appendix under the study map passes" 0 "$(mutate 's.documents.push({"id":"12","title":"Appendix — fixture","parent":"10","text":"Recapture lists."})')"

# A study can live inside another study (FR-023). A nested study is a [STUDY] node whose parent is a study; its map is a
# child of the parent study's map, and its row is in the index.
NEST='s.nodes.push({id:"7",identifier:"APIPE-70",title:"[STUDY] fixture child",parent:"1",labels:[],body:"child"},{id:"8",identifier:"APIPE-71",title:"[CHARTER] child",parent:"7",labels:[],body:"Question: is the child nested?"},{id:"9",identifier:"APIPE-72",title:"[LEDGER] Facts",parent:"7",labels:[],body:""}); s.documents.push({id:"13",title:"fixture child",parent:"10",text:"The child study."}); s.documents[1].text+="| child | APIPE-70 | APIPE-72 | doc 13 |\n";'
run "a study nested inside another, with its map under the parent's map, passes" 0 "$(mutate "$NEST")"
run "a nested study whose map sits under the index is no map for it" 1 "$(mutate "$NEST; s.documents[2].parent='11'")" "no map for APIPE-70"
run "a study inside a node that is not a study is a defect" 1 "$(mutate "$NEST; s.nodes[3].parent='2'")" "sits inside APIPE-51"
run "a nested study with no ledger is a defect" 1 "$(mutate "$NEST; s.nodes=s.nodes.filter(n=>n.id!=='9')")" "no ledger for APIPE-70"

# A canceled item needs no study home (FR-023 follow-up): the checker does not count it as a parentless defect.
run "a parentless canceled item is not a defect" 0 "$(mutate 's.nodes.push({id:"4",identifier:"APIPE-60",title:"[DEFERRED] stray",parent:null,labels:[],state:"canceled",body:""})')"

# An unreadable store is not certified: exit 2, not a pass.
bun "$check" --store files --store-dir "$tmp/missing" >/dev/null 2>&1
got=$?
[ "$got" -eq 2 ] || { echo "FAIL an unreadable store: exit $got, want 2"; exit 1; }
echo "ok   an unreadable store exits 2"

# FR-012: a store that cannot be read is not certified. Exit 2, one line on standard error, and no stack trace.
# A read that throws must not fall through to Node's default handler, which prints a stack and exits 1.
# NODE_NO_WARNINGS hides Node's module-type notice, which is not part of the checker's output.
uncertified_ok() { # <label> <stderr file>
  local label="$1" err="$2" lines
  grep -qE '^[[:space:]]+at ' "$err" && { echo "FAIL $label: a stack trace on standard error"; cat "$err"; exit 1; }
  lines="$(grep -vc '^store: ' "$err")"
  [ "$lines" -eq 1 ] || { echo "FAIL $label: want one message line on standard error, got $lines"; cat "$err"; exit 1; }
  echo "ok   $label (exit 2, one line, no stack trace)"
}

# An unreachable itsaplan base: a closed loopback port, so every request is refused (as in test-key-not-printed.sh).
keyfile="$tmp/unreachable-key"
printf 'UNREACHABLE-KEY\n' > "$keyfile"
chmod 600 "$keyfile"
bun "$check" --store itsaplan --project UNREACHABLE --base http://127.0.0.1:59993 --key-file "$keyfile" \
  >"$tmp/unreach.out" 2>"$tmp/unreach.err"
got=$?
[ "$got" -eq 2 ] || { echo "FAIL an unreachable itsaplan store: exit $got, want 2"; cat "$tmp/unreach.err"; exit 1; }
# The check reads through the store daemon (FR-108). With no daemon the refusal is a fetch failure; with a daemon
# running, it refuses a project it does not hold. Either names the refused request.
grep -qE -- "fetch failed|ECONNREFUSED|not in the daemon's config|not reachable" "$tmp/unreach.err" || { echo "FAIL an unreachable itsaplan store: the refused request is not named"; cat "$tmp/unreach.err"; exit 1; }
uncertified_ok "an unreachable itsaplan store is not certified" "$tmp/unreach.err"

# A files store whose node file is corrupt: the store cannot be read, so it is not certified, with the same output.
dir="$tmp/corrupt-files"
printf '%s' "$base" > "$tmp/seed.json"
bun "$store" --seed "$dir" "$tmp/seed.json" >/dev/null || { echo "seed failed: corrupt files store"; exit 1; }
printf 'not a node file\n' > "$dir/nodes/1.md"
bun "$check" --store files --store-dir "$dir" >"$tmp/corrupt.out" 2>"$tmp/corrupt.err"
got=$?
[ "$got" -eq 2 ] || { echo "FAIL a corrupt files store: exit $got, want 2"; cat "$tmp/corrupt.err"; exit 1; }
uncertified_ok "a corrupt files store is not certified" "$tmp/corrupt.err"

# A missing files store is not certified either, and prints no stack trace.
bun "$check" --store files --store-dir "$tmp/missing" >"$tmp/missing.out" 2>"$tmp/missing.err"
got=$?
[ "$got" -eq 2 ] || { echo "FAIL a missing files store: exit $got, want 2"; cat "$tmp/missing.err"; exit 1; }
uncertified_ok "a missing files store is not certified" "$tmp/missing.err"

echo "all FR-017 checks passed"
