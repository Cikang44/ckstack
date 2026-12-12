#!/usr/bin/env bash
# Oracle for FR-015 slice 5: the itsaplan adapter notes are in the store-contract skill, and nothing points at the old place.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$root/skills/store-contract/references/itsaplan-adapter.md" ] || { echo "missing skills/store-contract/references/itsaplan-adapter.md"; exit 1; }
[ ! -e "$root/skills/evidence-study/references/store-details.md" ] || { echo "store-details.md is still in evidence-study"; exit 1; }
if git -C "$root" grep -q "store-details" -- . ':!.git' ':!scripts/test-store-details-moved.sh'; then
  echo "something still points at store-details:"; git -C "$root" grep -n "store-details" -- . ':!.git' ':!scripts/test-store-details-moved.sh'; exit 1
fi
bash "$root/scripts/test-store-move.sh" >/dev/null || { echo "links into the store-contract skill do not resolve"; exit 1; }
echo "itsaplan adapter notes are in store-contract; no reference to the old file remains; links resolve"
