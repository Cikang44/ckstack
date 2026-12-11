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
variant "study with a cost that has no unit is refused" 's/disposition: human/disposition: study\n  - study: APIPE-75\n  - cost: expensive/' study-bad-cost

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

echo
if [ "$failures" -eq 0 ]; then echo "dispositions: all checks passed"; exit 0; fi
echo "dispositions: $failures check(s) failed"; exit 1
