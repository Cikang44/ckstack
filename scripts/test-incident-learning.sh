#!/usr/bin/env bash
# Oracle for FR-137 to FR-139: ck-ship says where sample findings go, when a postmortem is due and what it holds.
# It checks that the text is there, not that anyone follows it.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
text="$(cat "$root/skills/ck-ship/SKILL.md" "$root/skills/ck-ship/references/incidents.md" | tr -d '\r' | tr '\n' ' ')"
fails=0
expect() { case "$text" in *"$2"*) echo "ok   $1";; *) echo "FAIL $1"; fails=$((fails + 1));; esac; }
expect "a sample finding is a backlog node naming the change" 'Log each finding as a `backlog` node naming its change'
expect "the skill points at the triggers" '(references/incidents.md)'
expect "trigger: real users" 'it gets real users: anyone other than the people building it'
expect "trigger: a shipped defect" 'a shipped defect reaches them'
expect "trigger: a rollback by hand" 'a release is rolled back by hand'
expect "a trigger asks for a postmortem and a monitoring decision" 'write a postmortem and ask the owner to decide what will be monitored'
expect "the postmortem is blameless and in the store" 'blameless document in the store'
expect "the postmortem has its five parts" 'what happened, the impact, a timeline, the root cause and the actions'
expect "each action is a backlog node" 'Each action is also a node labelled `backlog`'
[ "$fails" -eq 0 ] && { echo "incident learning: green"; exit 0; }
echo "incident learning: $fails check(s) failed"; exit 1
