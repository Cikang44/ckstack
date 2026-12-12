#!/usr/bin/env bash
# Oracle for FR-013 slice C: each factory workflow skill names the contract's vocabulary and its check.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
for s in ck-ship ck-deliver tasks-to-mvp conductor factory-router; do
  f="$root/skills/$s/SKILL.md"
  [ -f "$f" ] || { echo "missing skills/$s/SKILL.md"; exit 1; }
  grep -q '^## Store$' "$f" || { echo "skills/$s/SKILL.md has no Store section"; exit 1; }
  grep -q 'store-contract/references/store-contract.md' "$f" || { echo "skills/$s/SKILL.md does not link the contract"; exit 1; }
  grep -qi 'vocabulary' "$f" || { echo "skills/$s/SKILL.md does not name the vocabulary"; exit 1; }
done
echo "factory workflow skills name the vocabulary: ck-ship, ck-deliver, tasks-to-mvp, conductor, factory-router"
