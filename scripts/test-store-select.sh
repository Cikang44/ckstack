#!/usr/bin/env bash
# Oracle for FR-015 slice 3: the store-select skill exists, asks the user for the store once per session, and makes
# the choice the store for every call in the session.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
f="$root/skills/store-select/SKILL.md"
[ -f "$f" ] || { echo "missing skills/store-select/SKILL.md"; exit 1; }
grep -q '^name: store-select$' "$f" || { echo "store-select has the wrong name"; exit 1; }
for needle in 'once per session' 'itsaplan' 'files' 'every call' 'refuse' 'store-contract/references/store-rules.md'; do
  grep -qi -- "$needle" "$f" || { echo "store-select does not say: $needle"; exit 1; }
done
echo "store-select: asks once per session, names both stores, and refuses to proceed without a choice"
