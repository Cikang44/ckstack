#!/usr/bin/env bash
# Oracle for FR-144, FR-145, FR-147 to FR-149 and FR-152: two delivery skills over one core. It reads the skills' text,
# so it cannot show that an agent follows them.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
S="$root/skills"
fails=0
expect() { if "${@:2}" >/dev/null 2>&1; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails + 1)); fi; }
has() { tr -d '\r' < "$S/$1" | tr '\n' ' ' | grep -qF -- "$2"; }
gone() { [ ! -e "$S/$1" ]; }
# specs keep the history; install.sh lists what it retires; this file names them to forbid them.
stale() { grep -rnE 'ck-deliver|task-lead|task-worker' "$S" "$root/scripts" "$root/README.md" | grep -vE 'scripts/(install|test-delivery-skills)\.sh'; }
no_stale() { ! stale; }
only_in_core() { [ "$(cd "$S" && grep -lF -- "$1" */SKILL.md)" = "delivery-core/SKILL.md" ]; }

for n in ck-deliver task-lead task-worker; do expect "$n is removed" gone "$n"; done
expect "nothing points at a removed skill" no_stale
stale | head -5
expect "the stop-reason table is only in the core" only_in_core '| `stopped-budget` |'
expect "the gate commands are only in the core" only_in_core 'sliceloop.py gates'
for s in deliver-subagent deliver-roles; do expect "$s follows the core" has "$s/SKILL.md" '(../delivery-core/SKILL.md)'; done
expect "deliver-roles keeps one agent for each role" has deliver-roles/SKILL.md 'One agent for each role, for the whole run'
expect "deliver-roles needs send" has deliver-roles/SKILL.md 'stop before any task and say that `send` is missing'
expect "deliver-subagent starts a fresh agent for every task and retry" has deliver-subagent/SKILL.md 'A fresh agent for every task and every retry'
for s in deliver-subagent deliver-roles delivery-core; do expect "$s keeps the three checking roles apart" has "$s/SKILL.md" 'three different'; done
expect "evidence-study collects through the contract" has evidence-study/SKILL.md 'delivery-core/references/orchestrator.md'
[ "$fails" -eq 0 ] && { echo "delivery skills: green"; exit 0; }
echo "delivery skills: $fails check(s) failed"; exit 1
