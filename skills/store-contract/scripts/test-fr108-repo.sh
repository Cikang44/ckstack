#!/usr/bin/env bash
# Oracle for FR-108 (S-006; DEC-001, DEC-005): only the shared store daemon reads the tracker key, and no session is given
# it or its value. Checks: (1) the programs in the repo that open a key file or read an ITSAPLAN key variable are the store
# daemon and the itsaplan bridge, and no other, except the FR-129 no-key oracle named below. The daemon must be found (a positive control for the detector). The bridge
# is a known reader whose owner step, S-006, is outside this slice. (2) The sentinel check, scripts/test-key-not-printed.sh,
# passes. This script reads no key file.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
tmp="$(tmpdir)"
trap 'rm -rf "$tmp"' EXIT
fails=0
expect() { if "${@:2}"; then echo "ok:   $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }

daemon_path="skills/store-contract/scripts/store-daemon.ts"
bridge_path="skills/store-contract/scripts/itsaplan-mcp-bridge.ts"
# The FR-129 no-key oracle is a test, not a reader: it names the key variable in order to check that no CLI reads it. It is
# allowed by name here (owner decision, 2026-12-22: allowlist the oracle). Any other program that names the variable fails.
allowed_test_path="skills/store-contract/scripts/test-cli-no-key.sh"

# A program opens a key file when it reads a path that names a key, or reads an ITSAPLAN key variable when it names one.
# This script is left out, since it spells out those patterns.
pattern='readFileSync\([^)]*[Kk]ey|\bcat [^|;]*[Kk]ey|ITSAPLAN_(API_)?KEY(_FILE)?'
readers="$(cd "$here" && grep -rlE --include='*.js' --include='*.mjs' --include='*.cjs' --include='*.ts' --include='*.sh' --include='*.py' \
  --exclude-dir=node_modules --exclude-dir=.git --exclude=test-fr108-repo.sh -e "$pattern" . | sed 's|^\./||' | sort)"

saw_daemon=0
unexpected=()
echo "programs that open a key file or read an ITSAPLAN key variable:"
while IFS= read -r file; do
  [ -n "$file" ] || continue
  echo "  $file"
  case "$file" in
    "$daemon_path") saw_daemon=1 ;;
    "$bridge_path") ;;
    "$allowed_test_path") ;;
    *) unexpected+=("$file") ;;
  esac
done <<< "$readers"
echo "  $bridge_path: a known reader, owner step S-006, outside this slice"
echo "  $allowed_test_path: an allowed test that names the variable to check it is not read (FR-129 oracle)"

found_daemon() { [ "$saw_daemon" -eq 1 ]; }
expect "the detector finds the store daemon, which reads its key file (positive control)" found_daemon
no_other_reader() { [ "${#unexpected[@]}" -eq 0 ]; }
expect "no program other than the store daemon and the bridge opens a key file or reads an ITSAPLAN key variable" no_other_reader
for file in ${unexpected[@]+"${unexpected[@]}"}; do echo "     unexpected reader: $file"; done

# The sentinel check: a sentinel planted in the daemon's key file reaches no argument, environment variable or output of another program.
timeout 120 bash "$here/scripts/test-key-not-printed.sh" >"$tmp/sentinel.out" 2>&1
sentinel_rc=$?
sentinel_ok() { [ "$sentinel_rc" -eq 0 ]; }
expect "the sentinel check passes (scripts/test-key-not-printed.sh)" sentinel_ok
if [ "$sentinel_rc" -ne 0 ]; then sed 's/^/     /' "$tmp/sentinel.out"; fi

if [ "$fails" -eq 0 ]; then echo "all FR-108 checks passed"; exit 0; fi
echo "$fails check(s) failed"
exit 1
