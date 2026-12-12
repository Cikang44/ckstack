#!/usr/bin/env bash
# Oracle for FR-013 slice B: the boundary checker refuses a label or a state outside the contract's vocabulary.
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
store="$here/skills/evidence-study/scripts/study-store.js"
check="$here/skills/store-contract/scripts/check-boundary.js"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
run() { # run <label> <want-exit> <labels-json> <extra-args...>
  local label="$1" want="$2" labels="$3"; shift 3
  local dir="$tmp/s-$RANDOM"
  node -e 'const [out, labels] = process.argv.slice(1); require("fs").writeFileSync(out, JSON.stringify({nodes:[{id:"1",title:"[WORK] FR-013 item",parent:null,labels:JSON.parse(labels),body:""}],notes:[{nodeId:"1",id:"1-1",body:"Oracle: pass",replyTo:null}],documents:[]}))' "$tmp/seed.json" "$labels"
  node "$store" --seed "$dir" "$tmp/seed.json" >/dev/null || { echo "seed failed: $label"; exit 1; }
  node "$check" --skill ck-ship --item 1 --store files --store-dir "$dir" "$@" >"$tmp/out" 2>&1
  local got=$?
  [ "$got" -eq "$want" ] || { echo "FAIL $label: exit $got, want $want"; cat "$tmp/out"; exit 1; }
  echo "ok   $label (exit $got)"
}
run "a listed label and a listed state pass" 0 '["risk","ws:2"]' --state in-progress
run "a label outside the vocabulary is a defect" 1 '["bogus-label"]'
run "a state outside the vocabulary is a defect" 1 '["risk"]' --state blocked
echo "vocabulary check: unlisted labels and states are refused, listed ones pass"
