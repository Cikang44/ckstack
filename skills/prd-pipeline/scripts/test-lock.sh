#!/usr/bin/env bash
# Oracle: spec.lock notices a changed requirement body, keeps a corrupt lock, upgrades a version 1 lock
# once, and trace reports the machine check it actually found.
set -u
S="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1: $(head -c 300 "$work/out")"; fails=$((fails + 1)); }
chain() { python3 -I "$S/chain.py" "$@" >"$work/out" 2>&1; }
spec() { # spec <dir> <second line of FR-001> [check of FR-002]
  mkdir -p "$1"
  cat > "$1/spec.md" <<SPEC
# Spec

- **FR-001** The system SHALL keep a deleted record.
  $2
  - check: test retention

  Given a deleted record
  Then it is retained

- **FR-002** The system SHALL log each delete.
  - check: ${3:-test log}

  Given a delete
  Then a log line exists

## Non-functional

Not applicable.
SPEC
  cat > "$1/plan.md" <<'PLAN'
- **S-001** keep
  - satisfies: FR-001
  - files: a.py
- **S-002** log
  - satisfies: FR-002
  - files: b.py
  - check: test log
PLAN
  cat > "$1/tasks.md" <<'TASKS'
- **T-001** keep
  - step: S-001
  - files: a.py
  - check: t
- **T-002** log
  - step: S-002
  - files: b.py
  - check: t
TASKS
}

d="$work/body"; spec "$d" "It keeps it for 7 days."
chain lock "$d" && grep -q '"version": 2' "$d/spec.lock" && ok "a new lock is version 2" || bad "a new lock is version 2"
spec "$d" "It deletes it after 1 hour."
chain lock "$d"; [ $? -eq 1 ] && grep -q "FR-001" "$work/out" && ok "a changed second line blocks a re-lock" || bad "a changed second line blocks a re-lock"
spec "$d" "It keeps it
  for 7 days."
rm -f "$d/spec.lock"; spec "$d" "It keeps it for 7 days."; chain lock "$d"; spec "$d" "It keeps it
  for 7 days."
chain lock "$d" && ok "re-wrapping a requirement is not a change" || bad "re-wrapping a requirement is not a change"
spec "$d" "It keeps it for 7 days."
sed -i 's/^Not applicable\./Changed section./' "$d/spec.md"
chain lock "$d" && ok "the section after the last requirement is not part of it" || bad "the section after the last requirement is not part of it"

d="$work/corrupt"; spec "$d" "It keeps it."; printf '{oops' > "$d/spec.lock"
chain lock "$d"; [ $? -eq 1 ] && [ "$(cat "$d/spec.lock")" = "{oops" ] && ok "lock keeps a corrupt spec.lock" || bad "lock keeps a corrupt spec.lock"
chain lock "$d" --accept-change; [ "$(cat "$d/spec.lock")" = "{oops" ] && ok "--accept-change keeps a corrupt spec.lock" || bad "--accept-change keeps a corrupt spec.lock"
chain trace "$d"; [ $? -eq 1 ] && grep -q "spec.lock" "$work/out" && ok "trace fails on a corrupt spec.lock" || bad "trace fails on a corrupt spec.lock"

d="$work/v1"; spec "$d" "It keeps it for 7 days."
python3 -I - "$d/spec.lock" <<'PY'
import hashlib, json, sys
h = lambda s: hashlib.sha256(s.encode()).hexdigest()[:16]
json.dump({"requirements": {"FR-001": h("The system SHALL keep a deleted record.\ntest retention"),
                            "FR-002": h("The system SHALL log each delete.\ntest log")}}, open(sys.argv[1], "w"))
PY
chain trace "$d"; [ $? -eq 0 ] && grep -q "version 1" "$work/out" && ok "trace accepts a clean version 1 lock and says so" || bad "trace accepts a clean version 1 lock and says so"
chain lock "$d" && grep -q '"version": 2' "$d/spec.lock" && grep -q "upgraded" "$work/out" && ok "lock upgrades a clean version 1 lock" || bad "lock upgrades a clean version 1 lock"

d="$work/column"; spec "$d" "It keeps it." "human-verified by the owner"
chain trace "$d"
grep -q "| FR-001 | S-001 | T-001 | no |" "$work/out" && ok "a step with no check shows no" || bad "a step with no check shows no"
grep -q "| FR-002 | S-002 | T-002 | human |" "$work/out" && ok "a human-verified requirement shows human" || bad "a human-verified requirement shows human"

[ "$fails" = 0 ] && { echo "test-lock: all checks passed"; exit 0; }
echo "test-lock: $fails FAILED"; exit 1
