#!/usr/bin/env bash
# Oracle for FR-012 slice C: ck-deliver names its boundary check, and the command exists.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
grep -q -- 'check-boundary.ts --skill ck-deliver' "$root/skills/ck-deliver/SKILL.md" || { echo "ck-deliver does not name its boundary check"; exit 1; }
[ -f "$root/skills/store-contract/scripts/check-boundary.ts" ] || { echo "the checker is missing"; exit 1; }
echo "ck-deliver names its boundary check; the checker exists"
