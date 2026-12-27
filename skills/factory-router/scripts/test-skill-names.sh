#!/usr/bin/env bash
# Oracle for the land -> ck-ship rename (S0 of the delivery-core plan).
# Every skill name the router or the driver can emit is a real skill, and nothing still points at `land`.
# Exits 0 only if every check holds.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../../.." && pwd)"
cd "$repo"
failures=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# 1. Every skill the router can invoke exists, and its frontmatter name matches its directory.
names="$(grep -oE 'invoke\("[a-z0-9-]+"' skills/prd-pipeline/scripts/route.py | sed 's/invoke("//; s/"//' | sort -u)"
[ -n "$names" ] && pass "route.py names skills to invoke ($(echo $names | tr '\n' ' '))" || fail "found no invoke(...) names in route.py"
for n in $names; do
  if [ -f "skills/$n/SKILL.md" ] && grep -q "^name: $n[[:space:]]*$" "skills/$n/SKILL.md"; then pass "route.py can invoke $n, and the skill exists under that name"; else fail "route.py can invoke $n, but skills/$n/SKILL.md is missing or named otherwise"; fi
done

# 2. The same for the driver's sets.
for n in $(python3 -I - <<'PY' | tr -d '\r'
import re
s = open("skills/delivery-core/scripts/drive.py").read()
for block in re.findall(r"(?:HANDOFF|NEEDS_HUMAN)\s*=\s*\{([^}]*)\}", s):
    for name in re.findall(r'"([a-z0-9-]+)"', block):
        print(name)
PY
); do
  if [ -f "skills/$n/SKILL.md" ] && grep -q "^name: $n[[:space:]]*$" "skills/$n/SKILL.md"; then pass "the driver names $n, and the skill exists"; else fail "the driver names $n, but no such skill exists"; fi
done

# 3. The old name is gone.
[ ! -e skills/land ] && pass "skills/land does not exist" || fail "skills/land still exists"
hits="$(grep -rnE '`land`|invoke land|invoke\("land"|HANDOFF = \{"land"|skills/land' skills --include='*.md' --include='*.py' --include='*.sh' --exclude=test-skill-names.sh --exclude=legacy-paseo-plane.md --exclude-dir=paseo --exclude-dir=paseo-advisor --exclude-dir=paseo-committee --exclude-dir=paseo-handoff --exclude-dir=paseo-help --exclude-dir=paseo-plugin --exclude-dir=ship 2>/dev/null)"
[ -z "$hits" ] && pass "nothing refers to the old skill name" || { fail "references to the old name remain:"; echo "$hits" | sed 's/^/     /'; }

echo
if [ "$failures" -eq 0 ]; then echo "skill names: all checks passed"; exit 0; fi
echo "skill names: $failures check(s) failed"; exit 1
