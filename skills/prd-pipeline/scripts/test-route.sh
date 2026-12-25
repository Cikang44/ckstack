#!/usr/bin/env bash
# Oracle for FR-101: route.py chooses the next skill deterministically by tier and phase.
# One fixture per state named in the frame. Exits 0 only if every expectation holds.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
route="$here/route.py"
chain="$here/chain.py"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

failures=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# Windows has no FIFO files, and creating a symlink needs Developer Mode or admin. The POSIX-only states
# are reported as SKIP there (never as ok) and run unchanged everywhere else.
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) windows=1 ;; *) windows=0 ;; esac
skipped=0
posix_only() {
  if [ "$windows" = 1 ]; then echo "SKIP $1 (POSIX-only: no FIFO files or symlinks on Windows)"; skipped=$((skipped + 1)); return 1; fi
  return 0
}

# route <dir> <tier> → prints "<action> <skill>" from route.py's JSON, or "error".
# Bounded: a router that hangs (on a FIFO, say) must fail the check, not stall the suite.
route() {
  timeout 20 python3 "$route" --tier "$2" "$1" 2>/dev/null | python3 -c 'import json,sys
try:
    r=json.load(sys.stdin)
    if r.get("action")=="ask" and not (r.get("question") and r.get("options")):
        print("ask - NOQUESTION")
    else:
        print(r.get("action","?"), r.get("skill") or "-")
except Exception:
    print("error")'
}

# expect <name> <dir> <tier> <expected action> <expected skill>
expect() {
  local name="$1" dir="$2" tier="$3" want_action="$4" want_skill="$5" got
  got="$(route "$dir" "$tier")"
  if [ "$got" = "$want_action $want_skill" ]; then pass "$name → $got"; else fail "$name: wanted '$want_action $want_skill', got '$got'"; fi
}

valid_spec() {
  cat <<'SPEC'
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
}

plan_valid() {
  cat <<'PLAN'
# Plan

- **S-001** Persist the preference in the chosen store.
  - satisfies: FR-001
  - files: src/prefs.ts
  - check: `npm test -- theme.persistence`
PLAN
}

tasks_valid() {
  cat <<'TASKS'
# Tasks

- **T-001** Write the persistence path.
  - step: S-001
  - files: src/prefs.ts
  - check: `npm test -- theme.persistence`
TASKS
}

# --- tiers 1 and 2: ck-ship, whatever the artefacts ------------------------------
d="$work/t12"; mkdir -p "$d"
expect "tier 1 goes to ck-ship" "$d" 1 invoke ck-ship
expect "tier 2 goes to ck-ship" "$d" 2 invoke ck-ship

# --- an undeclared tier is a question, never a silent action -----------------
expect "undeclared tier asks" "$d" "" ask -
expect "unknown tier asks" "$d" 4 ask -

# --- tier 3, phase from artefacts ---------------------------------------------
d="$work/empty"; mkdir -p "$d"
expect "tier 3, nothing yet → prd-authoring" "$d" 3 invoke prd-authoring

d="$work/prd"; mkdir -p "$d"; echo "# PRD" > "$d/prd.md"
expect "tier 3, PRD only → prd-to-spec" "$d" 3 invoke prd-to-spec

d="$work/badspec"; mkdir -p "$d"
sed '/check:/d' <(valid_spec) > "$d/spec.md"
expect "tier 3, invalid spec → prd-to-spec" "$d" 3 invoke prd-to-spec

d="$work/study"; mkdir -p "$d"
valid_spec | sed -e 's/disposition: human/disposition: study/' -e 's/^  - affects: FR-001$/  - affects: FR-001\n  - study: PROJ-75\n  - cost: 20 calls/' > "$d/spec.md"
expect "tier 3, study disposition → ask, never evidence-study" "$d" 3 ask -

d="$work/unlocked"; mkdir -p "$d"; valid_spec > "$d/spec.md"
expect "tier 3, valid spec, no lock → ask to approve and lock" "$d" 3 ask -

d="$work/noplan"; mkdir -p "$d"; valid_spec > "$d/spec.md"
"$chain" lock "$d" > /dev/null 2>&1
expect "tier 3, locked, no plan → spec-to-plan" "$d" 3 invoke spec-to-plan

d="$work/notasks"; mkdir -p "$d"; valid_spec > "$d/spec.md"; "$chain" lock "$d" > /dev/null 2>&1
plan_valid > "$d/plan.md"
expect "tier 3, plan but no tasks → plan-to-tasks" "$d" 3 invoke plan-to-tasks

d="$work/changed"; mkdir -p "$d"; valid_spec > "$d/spec.md"; "$chain" lock "$d" > /dev/null 2>&1
plan_valid > "$d/plan.md"; tasks_valid > "$d/tasks.md"
sed 's/persist the theme choice per account/persist the theme choice globally/' "$d/spec.md" > "$d/spec.tmp" && mv "$d/spec.tmp" "$d/spec.md"
expect "tier 3, requirement changed after lock → spec-evolution" "$d" 3 invoke spec-evolution

d="$work/traced"; mkdir -p "$d"; valid_spec > "$d/spec.md"; "$chain" lock "$d" > /dev/null 2>&1
plan_valid > "$d/plan.md"; tasks_valid > "$d/tasks.md"
expect "tier 3, fully traced → tasks-to-mvp" "$d" 3 invoke tasks-to-mvp

# --- review findings: order, drift as data, study guard on every tier ---------
d="$work/changed-noplan"; mkdir -p "$d"; valid_spec > "$d/spec.md"; "$chain" lock "$d" > /dev/null 2>&1
sed 's/persist the theme choice per account/persist the theme choice globally/' "$d/spec.md" > "$d/spec.tmp" && mv "$d/spec.tmp" "$d/spec.md"
expect "tier 3, changed after lock, no plan → spec-evolution before planning" "$d" 3 invoke spec-evolution

d="$work/removed"; mkdir -p "$d"
cat > "$d/spec.md" <<'SPEC'
# Spec — Fixture

## Functional requirements

- **FR-001** The system SHALL persist the theme choice per account.
  - check: `npm test -- theme.persistence`
  - Scenario: persistence
    - Given a signed-in user who chose dark
    - When they sign in from a new device
    - Then the interface renders dark

- **FR-002** The system SHALL export the theme choice.
  - check: `npm test -- theme.export`

## Non-functional requirements

### Maintainability

Not applicable: fixture.
SPEC
"$chain" lock "$d" > /dev/null 2>&1
awk 'BEGIN{skip=0} /^- \*\*FR-002\*\*/{skip=1} /^## Non-functional/{skip=0} !skip' "$d/spec.md" > "$d/spec.tmp" && mv "$d/spec.tmp" "$d/spec.md"
expect "tier 3, requirement removed after lock → spec-evolution" "$d" 3 invoke spec-evolution

d="$work/study-tier1"; mkdir -p "$d"
valid_spec | sed -e 's/disposition: human/disposition: study/' -e 's/^  - affects: FR-001$/  - affects: FR-001\n  - study: PROJ-75\n  - cost: 20 calls/' > "$d/spec.md"
expect "tier 1 with a study disposition → ask, never ck-ship past it" "$d" 1 ask -

d="$work/corrupt-lock"; mkdir -p "$d"; valid_spec > "$d/spec.md"; echo '[1, 2]' > "$d/spec.lock"
got="$(python3 "$route" --tier 3 "$d" 2>/dev/null | python3 -c 'import json,sys
try:
    print(json.load(sys.stdin).get("action","?"))
except Exception:
    print("no-json")')"
if [ "$got" = "stop" ]; then pass "an unreadable lock returns a stop object, not a traceback"; else fail "unreadable lock gave '$got', wanted a stop object"; fi

d="$work/study-invalid"; mkdir -p "$d"
valid_spec | sed -e 's/disposition: human/disposition: study/' -e 's/^  - affects: FR-001$/  - affects: FR-001\n  - study: PROJ-75\n  - cost: 20 calls/' -e '/check:/d' > "$d/spec.md"
expect "tier 3, study disposition in an invalid spec → ask" "$d" 3 ask -
expect "tier 2, study disposition in an invalid spec → ask" "$d" 2 ask -

d="$work/truncated-lock"; mkdir -p "$d"; valid_spec > "$d/spec.md"; "$chain" lock "$d" > /dev/null 2>&1
printf '%s' '{"requirements": {"FR-001"' > "$d/spec.lock"
sed 's/persist the theme choice per account/persist the theme choice globally/' "$d/spec.md" > "$d/spec.tmp" && mv "$d/spec.tmp" "$d/spec.md"
plan_valid > "$d/plan.md"; tasks_valid > "$d/tasks.md"
got="$(python3 "$route" --tier 3 "$d" 2>/dev/null | python3 -c 'import json,sys
try:
    print(json.load(sys.stdin).get("action","?"))
except Exception:
    print("no-json")')"
if [ "$got" = "stop" ]; then pass "a truncated lock with a changed requirement → stop, not tasks-to-mvp"; else fail "truncated lock gave '$got', wanted stop"; fi

# --- round 3 review: drift first, lock shape, one disposition rule ----------
d="$work/drift-invalid"; mkdir -p "$d"; valid_spec > "$d/spec.md"; "$chain" lock "$d" > /dev/null 2>&1
sed -e 's/persist the theme choice per account/persist the theme choice globally/' -e 's/^  - check: `npm test -- theme.persistence`$/  - note: no check here/' "$d/spec.md" > "$d/spec.tmp" && mv "$d/spec.tmp" "$d/spec.md"
expect "tier 3, changed locked requirement with an invalid spec → spec-evolution" "$d" 3 invoke spec-evolution

for shape in '{"requirements": null}' '{"note": "x"}' '{"requirements": {"FR-001": null}}'; do
  d="$work/lock-$(echo "$shape" | md5sum | cut -c1-6)"; mkdir -p "$d"; valid_spec > "$d/spec.md"; echo "$shape" > "$d/spec.lock"
  expect "malformed lock $shape → stop" "$d" 3 stop -
done

d="$work/unreadable-invalid"; mkdir -p "$d"; valid_spec | sed '/check:/d' > "$d/spec.md"; echo '{"requirements": {"FR-001"' > "$d/spec.lock"
expect "unreadable lock with an invalid spec → stop before any spec gate" "$d" 3 stop -

d="$work/two-disposition"; mkdir -p "$d"
valid_spec | sed -e 's/^  - disposition: human$/  - disposition: human\n  - disposition: study\n  - study: PROJ-75\n  - cost: 20 calls/' > "$d/spec.md"
expect "two disposition lines, one study → ask" "$d" 3 ask -
expect "two disposition lines, one study, tier 1 → ask" "$d" 1 ask -

d="$work/trailing-study"; mkdir -p "$d"
valid_spec | sed -e 's/disposition: human/disposition: study/' -e 's/^  - affects: FR-001$/  - affects: FR-001\n  - study: PROJ-75\n  - cost: 20 calls/' > "$d/spec.md"
expect "study with trailing text still asks" "$d" 1 ask -

# --- round 4 review: lock first, lenient decisions, stated precedence ------
d="$work/corrupt-lock-study"; mkdir -p "$d"
valid_spec | sed -e 's/disposition: human/disposition: study/' -e 's/^  - affects: FR-001$/  - affects: FR-001\n  - study: PROJ-75\n  - cost: 20 calls/' > "$d/spec.md"; echo '[1, 2]' > "$d/spec.lock"
expect "untrusted lock beats a study disposition at tier 3 → stop" "$d" 3 stop -
expect "untrusted lock beats a study disposition at tier 1 → stop" "$d" 1 stop -

d="$work/malformed-id-study"; mkdir -p "$d"
valid_spec | sed -e 's/DEC-001/DEC-1/g' -e 's/disposition: human/disposition: study/' -e 's/^  - affects: FR-001$/  - affects: FR-001\n  - study: PROJ-75\n  - cost: 20 calls/' > "$d/spec.md"
expect "a malformed decision id cannot hide a study → ask" "$d" 3 ask -

d="$work/lowercase-id-study"; mkdir -p "$d"
valid_spec | sed -e 's/DEC-001/dec-001/g' -e 's/disposition: human/disposition: study/' -e 's/^  - affects: FR-001$/  - affects: FR-001\n  - study: PROJ-75\n  - cost: 20 calls/' > "$d/spec.md"
expect "a lowercase decision id cannot hide a study → ask" "$d" 3 ask -

d="$work/changed-and-study"; mkdir -p "$d"; valid_spec > "$d/spec.md"; "$chain" lock "$d" > /dev/null 2>&1
sed -e 's/persist the theme choice per account/persist the theme choice globally/' -e 's/disposition: human/disposition: study/' -e 's/^  - affects: FR-001$/  - affects: FR-001\n  - study: PROJ-75\n  - cost: 20 calls/' "$d/spec.md" > "$d/spec.tmp" && mv "$d/spec.tmp" "$d/spec.md"
expect "a study outranks drift, as stated in the docstring → ask" "$d" 3 ask -

# --- round 5 review: every written form of a study request must ask ----------
form_case() {  # form_case <name> <sed script applied to the valid spec> [extra spec lines]
  local name="$1" script="$2" extra="${3:-}" d
  d="$work/form-$(echo "$name" | md5sum | cut -c1-8)"; mkdir -p "$d"
  { valid_spec | sed -e "$script"; [ -n "$extra" ] && printf '%s\n' "$extra"; } > "$d/spec.md"
  expect "study request as $name, tier 1 → ask" "$d" 1 ask -
  expect "study request as $name, tier 3 → ask" "$d" 3 ask -
}
form_case "a heading" $'s/^- \\*\\*DEC-001\\*\\* Which store holds the preference?$/## DEC-001: cache/\ns/disposition: human/disposition: study/\ns/^  - affects: FR-001$/  - affects: FR-001\\n  - study: PROJ-75\\n  - cost: 20 calls/' 
form_case "DEC without a hyphen" $'s/^- \\*\\*DEC-001\\*\\* Which store holds the preference?$/DEC001: cache/\ns/disposition: human/disposition: study/\ns/^  - affects: FR-001$/  - affects: FR-001\\n  - study: PROJ-75\\n  - cost: 20 calls/'
form_case "an inline disposition" 's/^  - disposition: human$/  - DEC-001 disposition: study\n  - study: PROJ-75\n  - cost: 20 calls/'
form_case "backticked study" 's/disposition: human/disposition: `study`/' 
form_case "a trailing period" 's/disposition: human/disposition: study./'
form_case "a bold label" 's/^  - disposition: human$/  - **Disposition:** study/'
form_case "a table row" 's/^  - disposition: human$/  - disposition: human/' '| DEC-001 | cache | study |'
form_case "a lowercase id" $'s/DEC-001/dec-001/g\ns/disposition: human/disposition: study/\ns/^  - affects: FR-001$/  - affects: FR-001\\n  - study: PROJ-75\\n  - cost: 20 calls/'

# study requests always ask, so add the study fields where the form did not
d="$work/notes-study"; mkdir -p "$d"
valid_spec | sed -e 's/disposition: human/disposition: study/' -e 's/^  - affects: FR-001$/  - affects: FR-001\n  - study: PROJ-75\n  - cost: 20 calls/' > "$d/spec.md"
expect "a study line under any heading still asks at tier 1" "$d" 1 ask -

d="$work/untrusted-no-tier"; mkdir -p "$d"; valid_spec > "$d/spec.md"; echo '[]' > "$d/spec.lock"
expect "untrusted lock with no tier → stop, not a tier question" "$d" "" stop -

# --- round 6: fail closed on the word, with a clearing marker recorded in the spec
d="$work/plain-study"; mkdir -p "$d"
valid_spec | sed 's/^- \*\*FR-001\*\* The system SHALL persist the theme choice per account.$/&\n\n- **FR-009** Run a study comparing the two parsers before release./' > "$d/spec.md"
expect "a plain study requirement, tier 1 → ask" "$d" 1 ask -
expect "a plain study requirement, tier 3 → ask" "$d" 3 ask -

d="$work/study-acked"; mkdir -p "$d"
valid_spec | sed 's/^- \*\*FR-001\*\* The system SHALL persist the theme choice per account.$/&\n\n- **FR-009** The parser handles the study-group field. study-ack: reviewed, not a request/' > "$d/spec.md"
expect "a reviewed study mention clears with study-ack → ck-ship" "$d" 1 invoke ck-ship

d="$work/study-no-tier"; mkdir -p "$d"
valid_spec | sed 's/disposition: human/disposition: study/' | sed 's/^  - affects: FR-001$/  - affects: FR-001\n  - study: PROJ-75\n  - cost: 20 calls/' > "$d/spec.md"
expect "a study request with no tier still asks about the study first" "$d" "" ask -

# --- round 7: a dangling lock, a lock with no spec, an empty digest --------
if posix_only "a dangling spec.lock symlink"; then
  d="$work/dangling-lock"; mkdir -p "$d"; valid_spec > "$d/spec.md"; ln -s "$d/missing-target.lock" "$d/spec.lock"
  expect "a dangling spec.lock symlink → stop, not an unlocked spec" "$d" 3 stop -
fi

d="$work/lock-no-spec"; mkdir -p "$d"; printf '%s' '{"requirements": {"FR-001": "abc"}}' > "$d/spec.lock"
expect "a lock with no spec.md → stop, not prd-authoring" "$d" 3 stop -

d="$work/empty-digest"; mkdir -p "$d"; valid_spec > "$d/spec.md"; echo '{"requirements": {"FR-001": ""}}' > "$d/spec.lock"
expect "an empty digest in the lock → stop" "$d" 3 stop -

# --- round 8: lock and drift at every tier ---------------------------------
d="$work/tier1-lock-no-spec"; mkdir -p "$d"; printf '%s' '{"requirements": {"FR-001": "abc"}}' > "$d/spec.lock"
expect "tier 1, lock with no spec → stop, not ck-ship" "$d" 1 stop -
expect "tier 2, lock with no spec → stop, not ck-ship" "$d" 2 stop -

d="$work/tier1-drift"; mkdir -p "$d"; valid_spec > "$d/spec.md"; "$chain" lock "$d" > /dev/null 2>&1
sed 's/persist the theme choice per account/persist the theme choice globally/' "$d/spec.md" > "$d/spec.tmp" && mv "$d/spec.tmp" "$d/spec.md"
expect "tier 1, changed locked requirement → spec-evolution, not ck-ship" "$d" 1 invoke spec-evolution
expect "tier 2, changed locked requirement → spec-evolution, not ck-ship" "$d" 2 invoke spec-evolution

# --- round 9: an unparseable spec with a lock is a stop, not a false drift ---
d="$work/junk-spec-locked"; mkdir -p "$d"; valid_spec > "$d/spec.md"; "$chain" lock "$d" > /dev/null 2>&1
printf '%s\n' '#### ((( not a spec' > "$d/spec.md"
expect "tier 3, locked, spec parses to nothing → stop, not a false spec-evolution" "$d" 3 stop -
expect "tier 1, locked, spec parses to nothing → stop, not a false spec-evolution" "$d" 1 stop -

d="$work/non-utf8-spec"; mkdir -p "$d"; printf '\xff\xfe\x00# FR-001\n' > "$d/spec.md"
expect "a non-UTF-8 spec → stop with a clear reason" "$d" 3 stop -

# --- round 10: a file the router reads that is not a regular file stops, never hangs ---
if posix_only "a spec.lock that is a FIFO"; then
  d="$work/fifo-lock"; mkdir -p "$d"; valid_spec > "$d/spec.md"; mkfifo "$d/spec.lock"
  expect "a spec.lock that is a FIFO → stop, not a hang" "$d" 3 stop -
  expect "a spec.lock that is a FIFO, tier 1 → stop, not ck-ship" "$d" 1 stop -
fi

if posix_only "a spec.md that is a FIFO"; then
  d="$work/fifo-spec"; mkdir -p "$d"; mkfifo "$d/spec.md"
  expect "a spec.md that is a FIFO → stop, not a hang" "$d" 3 stop -
fi

if posix_only "a plan.md that is a FIFO"; then
  d="$work/fifo-plan"; mkdir -p "$d"; valid_spec > "$d/spec.md"; "$chain" lock "$d" > /dev/null 2>&1; mkfifo "$d/plan.md"
  expect "a plan.md that is a FIFO → stop, not a hang" "$d" 3 stop -
fi

if posix_only "a dangling spec.md symlink"; then
  d="$work/dangling-spec"; mkdir -p "$d"; ln -s "$d/missing-spec.md" "$d/spec.md"
  expect "a dangling spec.md symlink → stop, not prd-authoring" "$d" 3 stop -
fi

# --- the router never names a study skill as its invocation ------------------
for f in "$work"/*/; do
  out="$(route "$f" 3)"
  case "$out" in
    invoke\ *) ;;
    ask\ *|stop\ *) ;;
    *) fail "route gave no valid action for $f: '$out'"; continue ;;
  esac
  case "$out" in *evidence-study*|*study-review*|*study-synthesis*) fail "a study skill was invoked for $f: $out" ;; esac
done
pass "every route is a valid action, and no study skill is invoked automatically"

echo
# --- decided decisions are not study requests; open ones still are -----------
d="$work/decided-study"; mkdir -p "$d"
valid_spec | sed -e 's/disposition: human/disposition: study/' \
  -e 's/^  - affects: FR-001$/  - affects: FR-001\n  - study: PROJ-75\n  - cost: 20 calls\n  - decided: accepted; the study ran as PROJ-75/' \
  -e 's/options: account table; client local storage/options: account table; a study table/' > "$d/spec.md"
# The fixture has no lock, so the router asks for approval; the check is that the question is not the study one.
got="$(timeout 20 python3 "$route" --tier 3 "$d" 2>/dev/null | python3 -c 'import json,sys
r=json.load(sys.stdin); print(r.get("question") or r.get("reason") or "")')"
case "$got" in *"commission an evidence study"*) fail "a decided decision with a study disposition asks to commission a study" ;; *) pass "a decided decision with a study disposition is not a study request" ;; esac
d="$work/open-study-options"; mkdir -p "$d"
valid_spec | sed -e 's/options: account table; client local storage/options: account table; a study table/' > "$d/spec.md"
expect "an open decision whose options name a study still asks" "$d" 3 ask -

if [ "$failures" -eq 0 ]; then note=""; [ "$skipped" -gt 0 ] && note=" ($skipped skipped: POSIX-only)"; echo "route: all checks passed$note"; exit 0; fi
echo "route: $failures check(s) failed"; exit 1
