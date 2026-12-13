#!/usr/bin/env bash
# Oracle for FR-011 slice 7: each store-writing skill names its boundary check, and the command it names exists.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
req() { # req <skill> <command-substring>
  grep -q -- "$2" "$root/skills/$1/SKILL.md" || { echo "skills/$1/SKILL.md does not name: $2"; exit 1; }
}
req ck-ship 'check-boundary.ts --skill ck-ship'
req tasks-to-mvp 'check-boundary.ts --skill tasks-to-mvp'
req study-review 'check-review.js'
req evidence-study 'validate-run.js'
for f in skills/store-contract/scripts/check-boundary.ts skills/evidence-study/scripts/check-review.js; do
  [ -f "$root/$f" ] || { echo "named check missing: $f"; exit 1; }
done
echo "boundary checks named in each store-writing skill; the commands exist"
