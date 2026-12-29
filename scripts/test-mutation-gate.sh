#!/usr/bin/env bash
# Oracle: specs/mutation-gate FR-001, FR-002 and FR-004. The mutation gate passes on a report, not on exit 0.
set -u
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$root/skills/delivery-core/scripts"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1: $(head -c 400 "$work/out" 2>/dev/null)"; fails=$((fails + 1)); }

r="$work/repo"; mkdir "$r"
g() { git -C "$r" -c user.name=t -c user.email=t@example.invalid "$@"; }
g init -q -b master; echo one >"$r/a.txt"; g add -A; g commit -q -m base; base="$(g rev-parse HEAD)"; echo two >>"$r/a.txt"

# The stand-in for a project's mutation command: it prints the report it is given and exits 0.
printf 'import sys\nprint("running")\nprint(open(sys.argv[1]).read())\n' >"$work/report.py"
gates() { python3 -I "$S/sliceloop.py" gates --no-freeze test --repo "$r" --base "$base" --declare a.txt --oracle true "$@"; }
# run <name> <exit code> <text expected in the output> <report json> [gates args...]
run() {
  local name="$1" code="$2" text="$3" got; printf '%s' "$4" >"$work/report.json"; shift 4
  gates --tier 2 --mutation "python3 ../report.py ../report.json" "$@" >"$work/out" 2>&1; got=$?
  if [ "$got" = "$code" ] && grep -qF -- "$text" "$work/out"; then ok "$name"; else bad "$name (exit $got, want $code)"; fi
}

clean='{"mutants": 3, "survived": [], "not_mutated": []}'
one='{"mutants": 3, "survived": [{"id": "m1", "file": "a.txt", "line": 2}], "not_mutated": []}'
printf '[{"id": "m1", "reason": "log text only"}]' >"$work/waived.json"
printf '[{"id": "m1", "reason": "  "}]' >"$work/blank.json"

run "a report with no survivor passes" 0 "3 mutants" "$clean"
run "exit 0 with no report fails" 1 "no mutation report" "all good"
run "a malformed report fails" 1 "no mutation report" '{"mutants": "3", "survived": [], "not_mutated": []}'
run "zero mutants with an unlisted changed file fails" 1 "a.txt" '{"mutants": 0, "survived": [], "not_mutated": []}'
run "zero mutants with every changed file listed passes" 0 "1 files not mutated" '{"mutants": 0, "survived": [], "not_mutated": ["a.txt"]}'
run "an unwaived survivor fails and names the line" 1 "a.txt:2" "$one"
run "a waived survivor passes" 0 "log text only" "$one" --waivers "$work/waived.json"
run "a waiver with no reason is not one" 1 "a.txt:2" "$one" --waivers "$work/blank.json"
run "a model check runs as an extra gate" 0 '"model-check"' "$clean" --model-check true
run "a failing model check fails the slice" 1 '"model-check"' "$clean" --model-check false

gates --tier 3 --mutation true --model-check true >"$work/out" 2>&1; got=$?
if [ "$got" = 1 ] && grep -qF "no mutation report" "$work/out"; then ok "a model check does not satisfy the mutation gate"; else bad "a model check does not satisfy the mutation gate (exit $got)"; fi

[ "$fails" = 0 ] && { echo "test-mutation-gate: all checks passed"; exit 0; }
echo "test-mutation-gate: $fails FAILED"; exit 1
