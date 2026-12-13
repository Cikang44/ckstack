#!/usr/bin/env bash
# Oracle for FR-012 slice C: conductor and ck-deliver name their boundary check, and the command exists.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
grep -q -- 'check-boundary.ts --skill conductor' "$root/skills/conductor/SKILL.md" || { echo "conductor does not name its boundary check"; exit 1; }
grep -q -- 'check-boundary.ts --skill ck-deliver' "$root/skills/ck-deliver/SKILL.md" || { echo "ck-deliver does not name its boundary check"; exit 1; }
[ -f "$root/skills/store-contract/scripts/check-boundary.ts" ] || { echo "the checker is missing"; exit 1; }
echo "conductor and ck-deliver name their boundary checks; the checker exists"
