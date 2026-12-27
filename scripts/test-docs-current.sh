#!/usr/bin/env bash
# Oracle: the README lists every skill and what the repo needs, no document names a default store, cited plan files
# exist, and intake takes the agent's label.
set -u
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }

missing=""
for d in skills/*/; do n="$(basename "$d")"; grep -qE "^  $n/ " README.md || missing="$missing $n"; done
[ -z "$missing" ] && ok "the README lists every skill" || bad "the README does not list:$missing"
for n in $(sed -n 's|^  \([a-z0-9-]*\)/ .*|\1|p' README.md); do [ -d "skills/$n" ] || bad "the README lists a skill that is gone: $n"; done
count="$(ls -d skills/*/ | wc -l | tr -d ' ')"
wrong="$(grep -oE '[0-9]+ skills' README.md | grep -v "^$count " || true)"
[ -z "$wrong" ] && ok "the README states no wrong skill count" || bad "the README says $wrong; there are $count"
for word in Bun PyYAML core.hooksPath; do grep -q "$word" README.md && ok "the README names $word" || bad "the README does not name $word"; done

hits="$(grep -rnE "contract's default|project's store is itsaplan|project the store is itsaplan|default folder for a file store\.$|project's own tracker, if it has one" --include='*.md' skills)"
hits="$hits$(grep -nE "^store is itsaplan" skills/skill-evolution/SKILL.md)"
[ -z "$hits" ] && ok "no document names a default store" || { bad "a document names a default store"; printf '%s\n' "$hits" | cut -c1-140; }
grep -q "There is no default store" skills/store-contract/references/store-rules.md && ok "the store rules say there is no default" || bad "the store rules do not say there is no default"

gone=""
for p in $(grep -rhoE 'plans/[A-Za-z0-9_.-]+\.md' --include='*.md' skills | sort -u); do [ -f "$p" ] || gone="$gone $p"; done
[ -z "$gone" ] && ok "cited plan files exist" || bad "cited plan files are missing:$gone"

out="$(python3 -I skills/delivery-core/scripts/intake.py classify --kind task "Optimize the query in listNodes")"
printf '%s' "$out" | grep -q '"kind": "task"' && ok "intake accepts the agent's label" || bad "intake rejected the agent's label: $out"
grep -q 'classify --kind' skills/delivery-core/SKILL.md && ok "delivery-core documents the label" || bad "delivery-core does not document the label"

[ "$fails" = 0 ] && { echo "test-docs-current: all checks passed"; exit 0; }
echo "test-docs-current: $fails FAILED"; exit 1
