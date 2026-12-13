#!/usr/bin/env bash
# Runs every oracle in the repository (FR-004): scripts/test-*.sh, skills/*/scripts/test-*.sh, and the test_*.py files
# under scripts/ and skills/*/scripts/. Prints each oracle's output in order. Runs them all, then exits 0 only if every
# one exits 0. Otherwise it names each failing script and exits 1.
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

failed=()
for f in "${oracles[@]}"; do
  echo "=== $f"
  case "$f" in
    *.py) python3 -I "$f" </dev/null ;;
    *)    bash "$f" </dev/null ;;
  esac
  rc=$?
  if [ "$rc" -ne 0 ]; then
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
