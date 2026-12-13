#!/usr/bin/env bash
# Oracle for FR-004: the single command exits non-zero and names the failing script when one oracle fails.
# It seeds a temporary tree with the runner, one failing oracle and passing oracles, and checks the runner's exit status
# and its output. The real suite is not run here.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
runner="$root/scripts/run-all-tests.sh"
failures=0
check() {  # check <name> <condition-result: 0 or 1> <detail>
  if [ "$2" -eq 0 ]; then echo "ok   $1"; else echo "FAIL $1"; echo "     $3"; failures=$((failures + 1)); fi
}

[ -f "$runner" ] || { echo "missing scripts/run-all-tests.sh"; exit 1; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/scripts" "$tmp/skills/seeded/scripts"
cp "$runner" "$tmp/scripts/run-all-tests.sh"
printf '#!/usr/bin/env bash\necho "ok   seeded pass in scripts"\nexit 0\n' > "$tmp/skills/seeded/scripts/test-seeded-skill.sh"
printf '#!/usr/bin/env python3\nprint("ok   seeded pass in python")\n' > "$tmp/skills/seeded/scripts/test_seeded.py"
printf '#!/usr/bin/env bash\necho "seeded failure"\nexit 1\n' > "$tmp/scripts/test-seeded-fail.sh"
printf '#!/usr/bin/env bash\necho "ok   seeded pass in scripts"\nexit 0\n' > "$tmp/scripts/test-seeded-pass.sh"

# Case 1: one failing oracle seeded.
out="$(bash "$tmp/scripts/run-all-tests.sh" 2>&1)"; rc=$?
check "one failing oracle: runner exits non-zero" "$([ "$rc" -ne 0 ] && echo 0 || echo 1)" "exit $rc"
check "one failing oracle: runner names scripts/test-seeded-fail.sh" \
  "$(printf '%s\n' "$out" | grep -qx 'failing script: scripts/test-seeded-fail.sh' && echo 0 || echo 1)" "$out"
check "one failing oracle: passing oracles still run after the failure" \
  "$(printf '%s\n' "$out" | grep -q 'ok   seeded pass in python' && printf '%s\n' "$out" | grep -q 'ok   seeded pass in scripts' && echo 0 || echo 1)" "$out"
check "one failing oracle: no passing oracle is named as failing" \
  "$(printf '%s\n' "$out" | grep -q 'failing script: .*test-seeded-pass\|failing script: .*test_seeded' && echo 1 || echo 0)" "$out"

# Case 2: the failing oracle removed; the runner exits 0.
rm "$tmp/scripts/test-seeded-fail.sh"
out="$(bash "$tmp/scripts/run-all-tests.sh" 2>&1)"; rc=$?
check "no failing oracle: runner exits 0" "$([ "$rc" -eq 0 ] && echo 0 || echo 1)" "exit $rc $out"

echo
if [ "$failures" -eq 0 ]; then echo "runner: names the failing script and exits non-zero; exits 0 when all pass"; exit 0; fi
echo "runner: $failures check(s) failed"
exit 1
