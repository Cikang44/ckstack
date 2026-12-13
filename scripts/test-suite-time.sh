#!/usr/bin/env bash
# Oracle for FR-013 (DEC-007): the single command (scripts/run-all-tests.sh) finishes within 1.5 times the baseline in
# scripts/suite-time-baseline.txt, recorded on this machine. Times one run of the command and compares the elapsed seconds.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
baseline_file="$root/scripts/suite-time-baseline.txt"
[ -f "$baseline_file" ] || { echo "missing scripts/suite-time-baseline.txt"; exit 1; }

baseline="$(awk '!/^#/ && NF { print $1; exit }' "$baseline_file")"
case "$baseline" in
  ''|*[!0-9.]*) echo "scripts/suite-time-baseline.txt has no numeric baseline"; exit 1 ;;
esac

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
start="$(date +%s.%N)"
bash "$root/scripts/run-all-tests.sh" > "$tmp" 2>&1
suite_rc=$?
end="$(date +%s.%N)"

elapsed="$(awk -v a="$start" -v b="$end" 'BEGIN { printf "%.2f", b - a }')"
limit="$(awk -v b="$baseline" 'BEGIN { printf "%.2f", 1.5 * b }')"
echo "single command: ${elapsed} s (baseline ${baseline} s, limit ${limit} s = 1.5 x baseline)"
echo "suite exit status: $suite_rc (failing oracles are reported by scripts/run-all-tests.sh itself)"
if awk -v e="$elapsed" -v l="$limit" 'BEGIN { exit !(e > l) }'; then
  echo "suite-time: ${elapsed} s is over the limit of ${limit} s (FR-013)"
  exit 1
fi
echo "suite-time: ${elapsed} s is within the limit of ${limit} s (FR-013)"
exit 0
