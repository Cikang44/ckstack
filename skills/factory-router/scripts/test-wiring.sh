#!/usr/bin/env bash
# Oracle for FR-102: the router is reachable as a factory skill entry point.
# Exits 0 only if every check holds. Runs from the repo; resolves the router the way the skill does.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
skill="$here/.."
repo="$(cd "$skill/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

failures=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# 1. The entry point exists, with the frontmatter a skill needs.
if [ -f "$skill/SKILL.md" ]; then pass "factory-router/SKILL.md exists"; else fail "factory-router/SKILL.md is missing"; fi
if grep -q '^name: factory-router$' "$skill/SKILL.md" 2>/dev/null; then pass "frontmatter names factory-router"; else fail "frontmatter does not name factory-router"; fi
if grep -q '^description: ' "$skill/SKILL.md" 2>/dev/null; then pass "frontmatter has a description"; else fail "frontmatter has no description"; fi

# The router, resolved the way the skill says to: the repo path, then the installed path.
route="$repo/skills/prd-pipeline/scripts/route.py"
[ -f "$route" ] || route="$HOME/.claude/skills/prd-pipeline/scripts/route.py"

# A fixture feature directory shared by the checks below.
feature="$work/feature"; mkdir -p "$feature"
cat > "$feature/spec.md" <<'SPEC'
# Spec — Fixture

## Functional requirements

- **FR-001** The system SHALL persist the theme choice per account.
  - check: `npm test -- theme.persistence`
  - Scenario: persistence
    - Given a signed-in user who chose dark
    - When they sign in from a new device
    - Then the interface renders dark

## Non-functional requirements

### Maintainability

Not applicable: fixture.
SPEC

# 2. The documented command runs, exactly as written, from the repo root, and prints one JSON action.
# The path in the document is the one that must resolve: a documented path that does not exist fails here.
# The grep below does not take "<" or ">", so "<skills>/x" arrives as "/x".
cmd="$(grep -o 'route\.py --tier [^`]*' "$skill/SKILL.md" 2>/dev/null | head -1)"
if [ -z "$cmd" ]; then
  fail "SKILL.md documents no route.py command"
else
  documented="$(grep -o '[A-Za-z0-9_./~-]*route\.py --tier' "$skill/SKILL.md" | head -1 | sed 's/ --tier$//')"
  # <skills> is the folder that holds the skills; in this repo that is skills/.
  documented="$(printf '%s' "$documented" | sed 's|^/|skills/|')"
  if [ -f "$repo/$documented" ]; then pass "the documented path resolves from the skills folder ($documented)"; else fail "the documented path does not resolve: $documented"; fi
  args="${cmd#route.py }"
  out="$(cd "$repo" && eval "python3 \"$documented\" ${args//specs\/<feature>/\"\$feature\"}" 2>/dev/null)"
  if printf '%s' "$out" | python3 -c 'import json,sys; r=json.load(sys.stdin); assert r["action"] in ("invoke","ask","stop")' 2>/dev/null; then
    pass "the documented command prints one valid JSON action"
  else
    fail "the documented command did not print a valid JSON action: $out"
  fi
fi

# 2b. The action table names the three actions the router prints, so a renamed action fails here.
for action in invoke ask stop; do
  if grep -q "^| \`$action\` |" "$skill/SKILL.md"; then pass "the action table documents \`$action\`"; else fail "the action table does not document \`$action\`"; fi
done

# 3. A study request is an ask, and the entry point never reports an invoke of a study skill.
study="$work/study"; mkdir -p "$study"
sed -e 's/^- \*\*FR-001\*\* The system SHALL persist the theme choice per account.$/&\n\n- **FR-009** Run a study comparing the two parsers before release./' "$feature/spec.md" > "$study/spec.md"
out="$(python3 "$route" --tier 3 "$study" 2>/dev/null)"
if printf '%s' "$out" | python3 -c 'import json,sys; r=json.load(sys.stdin); assert r["action"]=="ask"' 2>/dev/null; then
  pass "a study request returns ask through the entry point"
else
  fail "a study request did not return ask: $out"
fi

# 4. The pipeline skill points at the entry point, so an agent that loads it can find the router.
if grep -q 'factory-router' "$repo/skills/prd-pipeline/SKILL.md" 2>/dev/null; then
  pass "prd-pipeline/SKILL.md names factory-router"
else
  fail "prd-pipeline/SKILL.md does not name factory-router"
fi

# 5. The entry point names no study skill as something to invoke.
# A line that tells the reader to invoke a study skill. Prohibitions ("never invoke ...") do not count.
if grep -iE '(invoke|load|run|follow|start|use|call)' "$skill/SKILL.md" | grep -iE 'evidence-study|study-review|study-synthesis' | grep -ivE 'never|not |must not|do not' >/dev/null 2>&1; then
  fail "SKILL.md tells the reader to invoke a study skill"
else
  pass "SKILL.md never tells the reader to invoke a study skill"
fi

echo
if [ "$failures" -eq 0 ]; then echo "wiring: all checks passed"; exit 0; fi
echo "wiring: $failures check(s) failed"; exit 1
