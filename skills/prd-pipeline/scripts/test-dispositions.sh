#!/usr/bin/env bash
# Tests the tier-3 disposition check in chain.py against seeded defects.
# Exits 0 only if the clean fixture passes and every seeded defect is caught with exit 1.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
chain="$here/chain.py"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

clean="$work/clean.md"
cat > "$clean" <<'SPEC'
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

## Clarifications

- **[NEEDS CLARIFICATION: DEC-001 which store holds the preference?]**

## Open decisions

- **DEC-001** Which store holds the preference?
  - disposition: human
  - owner: product owner
  - options: account table; client local storage
  - recommend: account table
  - reason: the preference is per account, so it belongs with the account record
  - affects: FR-001
SPEC

failures=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# expect <name> <expected exit> <spec file>
expect() {
  local name="$1" want="$2" file="$3" dir got
  dir="$(mktemp -d -p "$work")"
  cp "$file" "$dir/spec.md"
  "$chain" spec "$dir" > "$dir/out.txt" 2>&1
  got=$?
  if [ "$got" -eq "$want" ]; then pass "$name (exit $got)"; else fail "$name: wanted exit $want, got $got"; sed 's/^/     /' "$dir/out.txt"; fi
}

# variant <name> <sed script>: write a mutated copy of the clean spec, then expect exit 1
variant() {
  local name="$1" script="$2" out="$work/$3.md"
  sed "$script" "$clean" > "$out"
  expect "$name" 1 "$out"
}

expect "clean fixture passes" 0 "$clean"
variant "missing disposition is refused" '/disposition: human/d' missing-disposition
variant "unknown disposition is refused" 's/disposition: human/disposition: maybe/' unknown-disposition
variant "missing owner is refused" '/owner: product owner/d' missing-owner
variant "one option is refused" 's/options: account table; client local storage/options: account table/' one-option
variant "affects an unknown requirement is refused" 's/affects: FR-001/affects: FR-099/' unknown-affects
variant "clarification without a decision is refused" 's/\[NEEDS CLARIFICATION: DEC-001 /[NEEDS CLARIFICATION: /' clarify-no-dec
variant "study without a study id is refused" 's/disposition: human/disposition: study\n  - cost: 20 calls/' study-no-id
variant "study with a cost that has no unit is refused" 's/disposition: human/disposition: study\n  - study: PROJ-75\n  - cost: expensive/' study-bad-cost

# Lock: a changed disposition must not pass silently after the lock was taken.
locked="$work/locked"
mkdir -p "$locked"
cp "$clean" "$locked/spec.md"
if "$chain" lock "$locked" > "$work/lock1.txt" 2>&1; then pass "lock records the clean spec"; else fail "lock refused the clean spec"; fi
sed 's/disposition: human/disposition: researcher/' "$clean" > "$locked/spec.md"
"$chain" lock "$locked" > "$work/lock2.txt" 2>&1
got=$?
if [ "$got" -eq 1 ] && grep -q "changed since spec.lock" "$work/lock2.txt"; then
  pass "a changed disposition is refused by lock (exit 1)"
else
  fail "a changed disposition was not refused by lock (exit $got)"; sed 's/^/     /' "$work/lock2.txt"
fi

# Coverage: decisions are not requirements, so a plan must not need a step for DEC-001.
planned="$work/planned"
mkdir -p "$planned"
cp "$clean" "$planned/spec.md"
printf '%s\n' '# Plan' '' '- **S-001** Persist the preference.' '  - satisfies: FR-001' '  - files: src/prefs.ts' '  - check: `npm test -- theme.persistence`' > "$planned/plan.md"
if "$chain" plan "$planned" > "$work/plan.txt" 2>&1; then pass "a plan covers requirements and ignores decisions"; else fail "plan demanded a step for a decision"; sed 's/^/     /' "$work/plan.txt"; fi

# Two disposition lines are ambiguous, and a malformed decision id is not silently skipped.
variant "two disposition lines are refused" 's/^  - disposition: human$/  - disposition: human\n  - disposition: study/' two-disposition

# The value must be exactly one of the three words. A first word followed by a reason is not a disposition.
variant "a disposition with a trailing reason is refused" 's/disposition: human/disposition: human because the parser is unknown/' trailing-reason
sed 's/disposition: human/disposition: Human/' "$clean" > "$work/upper-case.md"
expect "an upper-case disposition is accepted (exit 0)" 0 "$work/upper-case.md"
variant "a malformed decision id is refused" 's/DEC-001/DEC-1/' malformed-id

variant "a lowercase decision id is refused" 's/DEC-001/dec-001/' lowercase-id

# An open decision must recommend one of its options, and give a reason.
variant "an open decision with no recommend is refused" '/recommend: account table/d' missing-recommend
variant "a recommend that is not an option is refused" 's/recommend: account table/recommend: cookie/' recommend-not-option
variant "an open decision with no reason is refused" '/reason: the preference/d' missing-reason
sed 's/recommend: account table/recommend: Account Table/' "$clean" > "$work/recommend-case.md"
expect "a recommend matching an option in another case is accepted (exit 0)" 0 "$work/recommend-case.md"
sed -e '/recommend: account table/d' -e '/reason: the preference/d' -e 's/^  - affects: FR-001$/  - affects: FR-001\n  - decided: account table, accepted by the owner/' "$clean" > "$work/decided-no-recommend.md"
expect "a decided decision needs no recommend or reason (exit 0)" 0 "$work/decided-no-recommend.md"

echo
if [ "$failures" -eq 0 ]; then echo "dispositions: all checks passed"; exit 0; fi
echo "dispositions: $failures check(s) failed"; exit 1
