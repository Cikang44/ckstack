#!/usr/bin/env bash
# Oracle for FR-012 slice C: delivery-core names its boundary check, and the command exists.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
grep -q -- 'check-boundary.ts --skill delivery-core' "$root/skills/delivery-core/SKILL.md" || { echo "delivery-core does not name its boundary check"; exit 1; }
[ -f "$root/skills/store-contract/scripts/check-boundary.ts" ] || { echo "the checker is missing"; exit 1; }
echo "delivery-core names its boundary check; the checker exists"
