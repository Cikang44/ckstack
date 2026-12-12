#!/usr/bin/env bash
# Oracle for FR-012 slice A: conductor's marked comments are complete and unique, and a Done item has its evidence.
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
store="$here/skills/evidence-study/scripts/study-store.js"
check="$here/skills/store-contract/scripts/check-boundary.js"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
run() { # run <label> <want-exit> <notes-json-array-body>
  local label="$1" want="$2" notes="$3" dir="$tmp/s-$RANDOM"
  node -e 'require("fs").writeFileSync(process.argv[1], JSON.stringify({nodes:[{id:"1",title:"[WORK] FR-012 item",parent:null,labels:[],body:""}],notes:JSON.parse(process.argv[2]),documents:[]}))' "$tmp/seed.json" "$notes"
  node "$store" --seed "$dir" "$tmp/seed.json" >/dev/null || { echo "seed failed: $label"; exit 1; }
  node "$check" --skill conductor --item 1 --store files --store-dir "$dir" >"$tmp/out" 2>&1
  local got=$?
  [ "$got" -eq "$want" ] || { echo "FAIL $label: exit $got, want $want"; cat "$tmp/out"; exit 1; }
  echo "ok   $label (exit $got)"
}
note() { printf '{"nodeId":"1","id":"%s","body":%s,"replyTo":null}' "$1" "$(node -e 'process.stdout.write(JSON.stringify(process.argv[1]))' "$2")"; }
run "complete marked turns with unique seq" 0 "[$(note 1-1 '[role:builder][run:r1][seq:1] built the slice'),$(note 1-2 '[role:reviewer][run:r1][seq:2] accepted'),$(note 1-3 'Merged: bee814b')]"
run "a role turn with no run field is a defect" 1 "[$(note 1-1 '[role:builder][seq:1] built')]"
run "a duplicate turn (same run and seq) is a defect" 1 "[$(note 1-1 '[role:builder][run:r1][seq:1] built'),$(note 1-2 '[role:builder][run:r1][seq:1] built again')]"
run "Done with no merge and no done test is a defect" 1 "[$(note 1-1 '[role:builder][run:r1][seq:1] built'),$(note 1-2 'Done: finished')]"
run "Done with a done test and its result passes" 0 "[$(note 1-1 '[role:builder][run:r1][seq:1] built'),$(note 1-2 'Done: finished'),$(note 1-3 'Done test: the doc links resolve'),$(note 1-4 'Result: all 12 links resolve')]"
echo "conductor boundary: defects caught, complete cases pass"
