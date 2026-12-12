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
# FR-018 (APIPE-279): the seven study organisation rules (APIPE-276, D2 options B and D) are in the shared rule.
sec="$(awk '/^## Study organisation$/{f=1;next} /^## /{f=0} f' "$rule")"
[ -n "$sec" ] || { echo "store rules have no '## Study organisation' section"; exit 1; }
for n in 1 2 3 4 5 6 7; do
  printf '%s\n' "$sec" | grep -q "^$n\. " || { echo "study organisation rule $n is missing"; exit 1; }
done
printf '%s\n' "$sec" | grep -q 'study:<slug>' || { echo "rule 6 does not name the study:<slug> label"; exit 1; }
printf '%s\n' "$sec" | grep -q 'backlog, deferred or fr' || { echo "rule 5 does not name the backlog, deferred or fr labels"; exit 1; }
printf '%s\n' "$sec" | grep -q 'evolve-fact' || { echo "rule 7 does not name the evolve-fact work items"; exit 1; }

echo "store rules: shared rule present; every listed skill has a Store section; seven study organisation rules present"
