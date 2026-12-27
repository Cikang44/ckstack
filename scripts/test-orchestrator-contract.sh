#!/usr/bin/env bash
# Oracle for FR-146: the contract defines its five operations and each adapter says what it supports.
set -u
doc="$(cd "$(dirname "$0")/.." && pwd)/skills/delivery-core/references/orchestrator.md"
text="$(tr -d '\r' < "$doc" | tr '\n' ' ')"
fails=0
expect() { case "$text" in *"$2"*) echo "ok   $1";; *) echo "FAIL $1"; fails=$((fails + 1));; esac; }
for op in start wait result send stop; do expect "defines $op" "| \`$op\` |"; done
expect "the t3 adapter says what it supports" 'Supports `start`, `wait`, `result`, `send` and `stop`.'
expect "the subagent adapter says what it supports" 'Supports `start`, `wait` and `result`.'
expect "a missing operation stops the skill" 'stops and names the operation'
[ "$fails" -eq 0 ] && { echo "orchestrator contract: green"; exit 0; }
echo "orchestrator contract: $fails check(s) failed"; exit 1
