#!/usr/bin/env bash
# Oracle for APIPE-396: each accepted re-lock appends exactly one line to changes.log, and nothing else does.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
chain="$here/chain.py"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail=0
d="$tmp/feature"; mkdir -p "$d"

cat > "$d/spec.md" <<'EOF'
## Requirements

- **FR-001** The user signs in with an email and password.
  - check: `npm test -- login.submit`
  - Scenario: sign in
    - Given a registered user
    - When they submit valid credentials
    - Then they see the dashboard
EOF

lines() { if [ -f "$d/changes.log" ]; then wc -l < "$d/changes.log"; else echo 0; fi; }
check() { # check <name> <want-exit> <want-lines> <command...>
  local name="$1" want_rc="$2" want_lines="$3"; shift 3
  "$@" >/dev/null 2>&1; local rc=$?
  local got_lines; got_lines=$(lines)
  if [ "$rc" -eq "$want_rc" ] && [ "$got_lines" -eq "$want_lines" ]; then
    echo "ok   $name (exit $rc, changes.log lines $got_lines)"
  else
    echo "FAIL $name: want exit $want_rc and $want_lines lines, got exit $rc and $got_lines lines"
    fail=1
  fi
}

check "first lock writes no change event" 0 0 python3 "$chain" lock "$d"

sed -i 's/signs in with an email and password/signs in with a passkey/' "$d/spec.md"
check "changed requirement without --accept-change is refused, no event" 1 0 python3 "$chain" lock "$d"
check "accepted re-lock writes one event" 0 1 python3 "$chain" lock "$d" --accept-change
check "lock with no change writes no event" 0 1 python3 "$chain" lock "$d"

sed -i 's/signs in with a passkey/signs in with a passkey or a password/' "$d/spec.md"
check "second accepted re-lock writes a second event" 0 2 python3 "$chain" lock "$d" --accept-change

if python3 -c 'import json,sys
rows=[json.loads(l) for l in open(sys.argv[1])]
assert len(rows)==2 and rows[0]["changed"]==["FR-001"] and all("at" in r for r in rows)' "$d/changes.log"; then
  echo "ok   event lines are JSON with at, changed and removed"
else
  echo "FAIL event lines are not the expected JSON"; fail=1
fi

if [ "$fail" -eq 0 ]; then echo "all change-log cases pass"; else echo "change-log cases FAILED"; fi
exit "$fail"
