#!/usr/bin/env bash
# Oracle for FR-012 slice B: a ck-deliver feature folder is checked: the frame is valid (intake.py), the attempt
# budget is not exceeded, and the merge packet puts the oracle before the gates.
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
check="$here/skills/store-contract/scripts/check-boundary.js"
frame="$here/specs/boundary-conductor-deliver/frame.md"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
feature() { # feature <dir> <attempts-json-or-none> <packet-text-or-none>
  mkdir -p "$1"; cp "$frame" "$1/frame.md"
  [ "$2" != none ] && printf '%s' "$2" > "$1/attempts.json"
  [ "$3" != none ] && printf '%b' "$3" > "$1/merge-packet.md"
  return 0
}
run() { # run <label> <want-exit> <dir>
  node "$check" --skill ck-deliver --feature-dir "$3" >"$tmp/out" 2>&1
  local got=$?
  [ "$got" -eq "$2" ] || { echo "FAIL $1: exit $got, want $2"; cat "$tmp/out"; exit 1; }
  echo "ok   $1 (exit $got)"
}
feature "$tmp/ok" '{"attempts":1,"failures":["oracle red"]}' '# Merge packet\n\nOracle: scripts/test-check-deliver.sh\n\nGate: scope ok\n'
run "a complete feature passes" 0 "$tmp/ok"
feature "$tmp/notier" none none
sed -i 's/^Tier confirmed by:.*/Tier confirmed by:/' "$tmp/notier/frame.md"
run "a frame with no confirmed tier is a defect" 1 "$tmp/notier"
feature "$tmp/over" '{"attempts":4,"failures":["a","b","c","d"]}' none
run "more attempts than the budget of 3 is a defect" 1 "$tmp/over"
feature "$tmp/order" none '# Merge packet\n\nGate: scope ok\n\nOracle: scripts/test-check-deliver.sh\n'
run "a merge packet with the gates before the oracle is a defect" 1 "$tmp/order"
echo "ck-deliver boundary: defects caught, complete feature passes"
