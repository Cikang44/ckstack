#!/usr/bin/env bash
# Runs every oracle in the repository (FR-004): scripts/test-*.sh, skills/*/scripts/test-*.sh, and the test_*.py files
# under scripts/ and skills/*/scripts/. Prints each oracle's output in order. Runs them all, then exits 0 only if every
# one exits 0. Otherwise it names each failing script and exits 1.
#
# JOBS oracles run side by side (default 4; JOBS=1 runs them one at a time). An oracle that runs longer than
# TEST_TIMEOUT seconds (default 600) is stopped and counts as failed.
#
# Excluded: the two measurement checks (they call this runner and read its output and time, so running them here would
# recurse: scripts/test-oracle-count.sh and scripts/test-suite-time.sh), and scripts/test-runtime.sh, which runs every oracle
# on bun and so would recurse through the measurement checks.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root" || exit 2

excluded=(scripts/test-oracle-count.sh scripts/test-suite-time.sh scripts/test-runtime.sh)

shopt -s nullglob
candidates=(scripts/test-*.sh skills/*/scripts/test-*.sh scripts/test_*.py skills/*/scripts/test_*.py)
shopt -u nullglob

oracles=()
for f in "${candidates[@]}"; do
  skip=no
  for x in "${excluded[@]}"; do [ "$f" = "$x" ] && skip=yes; done
  [ "$skip" = no ] && oracles+=("$f")
done

if [ "${#oracles[@]}" -eq 0 ]; then
  echo "no oracles found under $root" >&2
  exit 2
fi

jobs="${JOBS:-4}"
limit="${TEST_TIMEOUT:-600}"
ckstack_run_dir="$(mktemp -d)"
trap 'rm -rf "$ckstack_run_dir"' EXIT
ckstack_run_guard=""
command -v timeout >/dev/null 2>&1 && ckstack_run_guard="timeout $limit"

# run_one <index> <oracle>: output goes to <index>.log, the exit status to <index>.rc.
run_one() {
  case "$2" in
    *.py) $ckstack_run_guard python3 -I "$2" </dev/null >"$ckstack_run_dir/$1.log" 2>&1 ;;
    *)    $ckstack_run_guard bash "$2" </dev/null >"$ckstack_run_dir/$1.log" 2>&1 ;;
  esac
  local rc=$?
  echo "$rc" >"$ckstack_run_dir/$1.rc"
  echo "finished $2 (exit $rc)" >&2
}
export -f run_one
# Long names: Windows ignores case in environment names, and a test may use OUT or GUARD itself.
export ckstack_run_guard ckstack_run_dir
for i in "${!oracles[@]}"; do printf '%s\0%s\0' "$i" "${oracles[$i]}"; done |
  xargs -0 -n 2 -P "$jobs" bash -c 'run_one "$1" "$2"' _

failed=()
for i in "${!oracles[@]}"; do
  f="${oracles[$i]}"
  echo "=== $f"
  cat "$ckstack_run_dir/$i.log" 2>/dev/null
  rc="$(cat "$ckstack_run_dir/$i.rc" 2>/dev/null || echo "no status")"
  if [ "$rc" != 0 ]; then
    echo "--- FAILED: $f (exit $rc)"
    failed+=("$f")
  fi
done

echo
echo "oracles run: ${#oracles[@]}; failed: ${#failed[@]}"
if [ "${#failed[@]}" -gt 0 ]; then
  for f in "${failed[@]}"; do echo "failing script: $f"; done
  exit 1
fi
exit 0
