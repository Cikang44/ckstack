#!/usr/bin/env bash
# Oracle for FR-012 slice B: a delivery-core feature folder is checked: the frame is valid (intake.py), the attempt
# budget is not exceeded, and the merge packet puts the oracle before the gates.
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
check="$here/skills/store-contract/scripts/check-boundary.ts"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
frame="$tmp/frame.md"
cat > "$frame" <<'FRAME'
# FR-012 — Boundary checks for delivery-core

Requirement id: FR-012
Problem: A fixture frame for the delivery-core boundary oracle.
Non-goals: none for the fixture.
Success measure: The oracle runs against a valid frame.
Blast radius: Tier 2 for the fixture.
Tier confirmed by: fixture, tier 2
FRAME
feature() { # feature <dir> <attempts-json-or-none> <packet-text-or-none>
  mkdir -p "$1"; cp "$frame" "$1/frame.md"
  [ "$2" != none ] && printf '%s' "$2" > "$1/attempts.json"
  [ "$3" != none ] && printf '%b' "$3" > "$1/merge-packet.md"
  return 0
}
run() { # run <label> <want-exit> <dir>
  bun "$check" --skill delivery-core --feature-dir "$3" >"$tmp/out" 2>&1
  local got=$?
  [ "$got" -eq "$2" ] || { echo "FAIL $1: exit $got, want $2"; cat "$tmp/out"; exit 1; }
  echo "ok   $1 (exit $got)"
}
feature "$tmp/ok" '{"attempts":1,"failures":["oracle red"]}' '# Merge packet\n\nOracle: scripts/test-chedelivery-core.sh\n\nGate: scope ok\n'
run "a complete feature passes" 0 "$tmp/ok"
feature "$tmp/notier" none none
sed -i 's/^Tier confirmed by:.*/Tier confirmed by:/' "$tmp/notier/frame.md"
run "a frame with no confirmed tier is a defect" 1 "$tmp/notier"
feature "$tmp/over" '{"attempts":4,"failures":["a","b","c","d"]}' none
run "more attempts than the budget of 3 is a defect" 1 "$tmp/over"
feature "$tmp/order" none '# Merge packet\n\nGate: scope ok\n\nOracle: scripts/test-chedelivery-core.sh\n'
run "a merge packet with the gates before the oracle is a defect" 1 "$tmp/order"
# The Done rule (FR-026): done needs the feature branch merged into the default branch, observed in git.
repo="$tmp/repo"; mkdir -p "$repo"
git -C "$repo" init -q -b master && git -C "$repo" -c user.email=t@t -c user.name=t commit -q --allow-empty -m base
git -C "$repo" checkout -q -b feat && git -C "$repo" -c user.email=t@t -c user.name=t commit -q --allow-empty -m feature
git -C "$repo" checkout -q master
feature "$tmp/done" '{"attempts":1,"failures":["oracle red"]}' '# Merge packet\n\nOracle: scripts/test-chedelivery-core.sh\n\nGate: scope ok\n'
bun "$check" --skill delivery-core --feature-dir "$tmp/done" --state done --branch feat --default master --repo "$repo" >"$tmp/out" 2>&1
got=$?; [ "$got" -eq 1 ] || { echo "FAIL done with the branch not merged: exit $got, want 1"; cat "$tmp/out"; exit 1; }
grep -q "not merged" "$tmp/out" || { echo "FAIL done with the branch not merged: no 'not merged' defect"; cat "$tmp/out"; exit 1; }
echo "ok   done with the branch not merged is a defect (exit 1)"
git -C "$repo" -c user.email=t@t -c user.name=t merge -q --no-ff feat -m "merge feat"
bun "$check" --skill delivery-core --feature-dir "$tmp/done" --state done --branch feat --default master --repo "$repo" >"$tmp/out" 2>&1
got=$?; [ "$got" -eq 0 ] || { echo "FAIL done with the branch merged: exit $got, want 0"; cat "$tmp/out"; exit 1; }
echo "ok   done with the branch merged passes (exit 0)"

# The tracker record (FR-026): an item needs an Oracle note; a Done note needs a Merged note.
seedtrack() { # seedtrack <dir> <notes-json-array>
  printf '%s' "[{\"id\":\"1\",\"identifier\":\"APIPE-282\",\"title\":\"[FR-025] fixture\",\"parent\":null,\"labels\":[\"fr\"],\"body\":\"\"}]" > "$1.nodes.json"
  printf '{"nodes":%s,"documents":[],"notes":%s}' "$(cat "$1.nodes.json")" "$2" > "$1.seed.json"
  bun "$here/skills/store-contract/scripts/study-store.ts" --seed "$1" "$1.seed.json" >/dev/null
}
seedtrack "$tmp/track-none" '[]'
bun "$check" --skill delivery-core --feature-dir "$tmp/ok" --item 1 --store files --store-dir "$tmp/track-none" >"$tmp/out" 2>&1
got=$?; [ "$got" -eq 1 ] || { echo "FAIL an item with no Oracle note: exit $got, want 1"; cat "$tmp/out"; exit 1; }
grep -q "no Oracle note" "$tmp/out" || { echo "FAIL an item with no Oracle note: no defect named"; cat "$tmp/out"; exit 1; }
echo "ok   an item with no Oracle note is a defect (exit 1)"
seedtrack "$tmp/track-done" '[{"nodeId":"1","id":"n1","body":"Oracle: scripts/test-chedelivery-core.sh"},{"nodeId":"1","id":"n2","body":"Done: final merge observed"}]'
bun "$check" --skill delivery-core --feature-dir "$tmp/ok" --item 1 --store files --store-dir "$tmp/track-done" >"$tmp/out" 2>&1
got=$?; [ "$got" -eq 1 ] || { echo "FAIL Done with no Merged note: exit $got, want 1"; cat "$tmp/out"; exit 1; }
grep -q "Done is recorded with no Merged note" "$tmp/out" || { echo "FAIL Done with no Merged note: defect not named"; cat "$tmp/out"; exit 1; }
echo "ok   Done with no Merged note is a defect (exit 1)"
seedtrack "$tmp/track-ok" '[{"nodeId":"1","id":"n1","body":"Oracle: scripts/test-chedelivery-core.sh"},{"nodeId":"1","id":"n2","body":"Merged: 658d21f on master"},{"nodeId":"1","id":"n3","body":"Done: final merge observed"}]'
bun "$check" --skill delivery-core --feature-dir "$tmp/ok" --item 1 --store files --store-dir "$tmp/track-ok" >"$tmp/out" 2>&1
got=$?; [ "$got" -eq 0 ] || { echo "FAIL a complete tracker record: exit $got, want 0"; cat "$tmp/out"; exit 1; }
echo "ok   a complete tracker record passes (exit 0)"

echo "delivery-core boundary: defects caught, complete feature passes"
