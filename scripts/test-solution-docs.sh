#!/usr/bin/env bash
# Oracle for FR-016 slice B: each store solution has its own README; the contract's layout table matches the code.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
s="$root/skills/store-contract"
for f in "$s/itsaplan/README.md" "$s/files/README.md"; do [ -f "$f" ] || { echo "missing ${f#$root/}"; exit 1; }; done
[ ! -e "$s/references/itsaplan-adapter.md" ] || { echo "itsaplan-adapter.md should have moved to itsaplan/README.md"; exit 1; }
grep -q 'itsaplan/' "$s/SKILL.md" && grep -q 'files/' "$s/SKILL.md" || { echo "store-contract SKILL.md does not name both solution folders"; exit 1; }
if grep -q 'nodes\.json\|documents/\*\.json\|notes/<id>\.jsonl' "$s/references/store-contract.md"; then echo "the contract still describes the retired layout"; exit 1; fi
grep -q 'nodes/<id>\.md' "$s/references/store-contract.md" || { echo "the contract does not show the current files layout"; exit 1; }
bash "$root/scripts/test-store-move.sh" >/dev/null || { echo "links do not resolve"; exit 1; }
echo "solution docs: itsaplan and files each have a README; the contract's layout matches the code"
