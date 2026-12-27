#!/usr/bin/env bash
# Oracle for the run pointers: the stage skills that carry a code change name deliver-subagent as its runner, and no skill says
# it drives a `run` command that has no runner. Checks the skills themselves, so a stale pointer fails here.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
fails=0
expect() { if "${@:2}"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails + 1)); fi; }
names_the_runner() { grep -q 'deliver-subagent' "$root/skills/$1/SKILL.md"; }
no_stale_run_claim() { ! grep -q 'drives the `run` command' "$root/skills/$1/SKILL.md"; }
expect "ck-ship names the delivery runners for a code change" names_the_runner ck-ship
expect "tasks-to-mvp names the delivery runners for a code run" names_the_runner tasks-to-mvp
expect "factory-router says the run command is the delivery skills'" names_the_runner factory-router
expect "tasks-to-mvp no longer says it drives a run command" no_stale_run_claim tasks-to-mvp
[ "$fails" -eq 0 ] && { echo "run pointers: green"; exit 0; }
echo "run pointers: $fails check(s) failed"; exit 1
