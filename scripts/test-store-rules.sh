#!/usr/bin/env bash
# Oracle for FR-011 slice 1: one shared store rule, and a Store section in each skill that reads or writes the store.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
rule="$root/skills/store-contract/references/store-rules.md"
[ -f "$rule" ] || { echo "missing skills/store-contract/references/store-rules.md"; exit 1; }
grep -q '\.ckstack/' "$rule" || { echo "rule does not name the default file-store folder .ckstack/"; exit 1; }
grep -q 'work item' "$rule" || { echo "rule does not record the work-item exception"; exit 1; }
for s in evidence-study study-review study-synthesis ck-ship ck-deliver tasks-to-mvp conductor; do
  f="$root/skills/$s/SKILL.md"
  [ -f "$f" ] || { echo "missing skills/$s/SKILL.md"; exit 1; }
  grep -q '^## Store$' "$f" || { echo "skills/$s/SKILL.md has no '## Store' section"; exit 1; }
  grep -q 'references/store-rules.md' "$f" || { echo "skills/$s/SKILL.md does not link the shared rule"; exit 1; }
done
echo "store rules: shared rule present; every listed skill has a Store section"
