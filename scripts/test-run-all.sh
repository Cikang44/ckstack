#!/usr/bin/env bash
# The test runner runs tests side by side, prints them in order, names every failure and stops a hung test.
# It runs on a copy of the runner in a scratch tree, so it does not recurse into the real suite.
set -u
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/scripts"; cp "$root/scripts/run-all-tests.sh" "$T/scripts/"
fails=0
check() { if [ "$1" = 0 ]; then echo "ok   $2"; else echo "FAIL $2"; fails=$((fails + 1)); fi; }

for n in 1 2 3 4; do printf 'sleep 3\necho "ran %s"\n' "$n" >"$T/scripts/test-$n.sh"; done
start=$SECONDS
JOBS=4 bash "$T/scripts/run-all-tests.sh" >"$T/out" 2>&1; rc=$?
took=$((SECONDS - start))
[ "$rc" = 0 ] && [ "$took" -lt 9 ]; check $? "four 3 s tests run side by side (took ${took} s)"
[ "$(grep -o '^ran [0-9]' "$T/out" | tr -d '\n')" = "ran 1ran 2ran 3ran 4" ]; check $? "output is in file order"

printf 'exit 3\n' >"$T/scripts/test-2.sh"
printf 'sleep 30\n' >"$T/scripts/test-3.sh"
start=$SECONDS
JOBS=4 TEST_TIMEOUT=5 bash "$T/scripts/run-all-tests.sh" >"$T/out" 2>&1; rc=$?
took=$((SECONDS - start))
[ "$rc" = 1 ] && grep -q "^failing script: scripts/test-2.sh" "$T/out" && grep -q "oracles run: 4; failed: 2" "$T/out"
check $? "every failure is named and counted"
grep -q "^failing script: scripts/test-3.sh" "$T/out" && [ "$took" -lt 20 ]; check $? "a hung test is stopped (took ${took} s)"

# A test's own environment variables reach the programs it starts. Windows ignores case in their names, so a
# runner variable called `out` would replace a test's OUT.
rm -f "$T"/scripts/test-*.sh
printf '%s\n' 'got="$(OUT=mine GUARD=mine JOBSDIR=mine python3 -I -c "import os; print(os.environ[\"OUT\"], os.environ[\"GUARD\"])")"' '[ "$got" = "mine mine" ] || { echo "got $got"; exit 1; }' >"$T/scripts/test-env.sh"
bash "$T/scripts/run-all-tests.sh" >"$T/out" 2>&1; check $? "the runner's variables do not shadow a test's"

[ "$fails" = 0 ] && { echo "test-run-all: all checks passed"; exit 0; }
echo "test-run-all: $fails FAILED"; exit 1
