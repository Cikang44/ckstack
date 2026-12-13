#!/usr/bin/env bash
# Oracle for FR-005: the number of passing oracle cases is at least the recorded baseline (scripts/oracle-baseline.txt).
# The count is the number of lines beginning "ok " in the output of scripts/run-all-tests.sh (see the baseline file for the method).
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
baseline_file="$root/scripts/oracle-baseline.txt"
[ -f "$baseline_file" ] || { echo "missing scripts/oracle-baseline.txt"; exit 1; }

baseline="$(awk '!/^#/ && NF { print $1; exit }' "$baseline_file")"
case "$baseline" in
  ''|*[!0-9]*) echo "scripts/oracle-baseline.txt has no whole-number baseline"; exit 1 ;;
esac

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
bash "$root/scripts/run-all-tests.sh" > "$tmp" 2>&1
suite_rc=$?
current="$(grep -c '^ok ' "$tmp")"

echo "oracle cases passing: $current (baseline $baseline)"
echo "suite exit status: $suite_rc (failing oracles are reported by scripts/run-all-tests.sh itself)"
if [ "$current" -lt "$baseline" ]; then
  echo "oracle-count: $current is below the baseline of $baseline; oracle cases were removed or weakened (FR-005)"
  exit 1
fi
echo "oracle-count: $current is at least the baseline of $baseline (FR-005)"
exit 0
