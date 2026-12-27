#!/usr/bin/env bash
# Oracle for FR-104 (slice S-1): every open question the factory raises carries at least two options and
# one recommended option with a reason, and the prose states the auto/orchestrated rule and the human-only stop.
# Exit 0 only when every check passes.
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
fails=0

check() { # check <label> <file> <extended-regex> : one line of the file must match (case-insensitive)
  if grep -Eqi -- "$3" "$here/$2"; then
    echo "ok   $1"
  else
    echo "FAIL $1: no line in $2 matches /$3/"
    fails=$((fails + 1))
  fi
}

PRD=skills/prd-authoring/SKILL.md
DELIVER=skills/delivery-core/SKILL.md
ROUTER=skills/factory-router/SKILL.md
STUDY=skills/evidence-study/SKILL.md

# 1. Each declared file: an open question carries a recommended option and a reason, on one line.
for f in "$PRD" "$DELIVER" "$ROUTER" "$STUDY"; do
  check "recommendation and reason in $f" "$f" 'recommend.*reason|reason.*recommend'
done

# 2. prd-authoring and evidence-study: the two-options rule.
check "two-options rule in $PRD" "$PRD" 'at least two options|two or more options'
check "two-options rule in $STUDY" "$STUDY" 'at least two options|two or more options'

# 3. delivery-core and factory-router: an auto or orchestrated run proceeds on the recommendation, flagged.
for f in "$DELIVER" "$ROUTER"; do
  check "proceed rule names auto or orchestrated in $f" "$f" 'auto.deliver|orchestrated'
  check "proceed flag \"proceeding on recommendation\" in $f" "$f" 'proceeding on recommendation'
done

# 4. delivery-core and factory-router: human-only items still stop, and never proceed on a recommendation.
for f in "$DELIVER" "$ROUTER"; do
  check "human-only stop in $f" "$f" 'human-only.*(stop|never proceed)|(stop|never proceed).*human-only'
  check "human-only never proceeds on a recommendation in $f" "$f" 'human-only.*recommendation|recommendation.*human-only'
done

if [ "$fails" -ne 0 ]; then
  echo "FAILED: $fails check(s)"
  exit 1
fi
echo "PASS: all open-question prose checks"
exit 0
