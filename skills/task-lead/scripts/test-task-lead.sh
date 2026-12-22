#!/usr/bin/env bash
# Oracle for the task-lead skill: its SKILL.md names the daemon's inbox tools by their real names, in the order of the loop,
# links the inbox reference, and keeps the frontmatter rules. The tool names are read from the code, so a renamed tool fails here.
set -u
root="$(cd "$(dirname "$0")/../../.." && pwd)"
skill="$root/skills/task-lead"
tools="$root/skills/store-contract/scripts/store-tools.ts"
fails=0
expect() { if "${@:2}"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails + 1)); fi; }

frontmatter_ok() {
  python3 - "$skill/SKILL.md" task-lead <<'PY'
import re, sys
text = open(sys.argv[1]).read()
m = re.match(r"^---\n(.*?)\n---\n", text, re.S)
if not m:
    sys.exit(1)
fm = {}
for line in m.group(1).splitlines():
    if ": " in line:
        k, v = line.split(": ", 1)
        fm[k] = v
import yaml
try:
    yaml.safe_load(m.group(1))
except yaml.YAMLError:
    sys.exit(1)
desc = fm.get("description", "")
ok = fm.get("name") == sys.argv[2] and 0 < len(desc) <= 1024 and "<" not in desc and ">" not in desc
sys.exit(0 if ok else 1)
PY
}

every_tool_is_real() {
  local known; known="$(grep -oE 'name: "inbox_[a-z_]+"' "$tools" | sed 's/name: "//; s/"//' | sort -u)"
  local named; named="$(grep -oE 'inbox_[a-z_]+' "$skill/SKILL.md" | sort -u)"
  [ -n "$named" ] || return 1
  for t in $named; do printf '%s\n' "$known" | grep -qx "$t" || { echo "  not a tool in store-tools.ts: $t"; return 1; }; done
}

loop_in_order() {
  python3 - "$skill/SKILL.md" inbox_route inbox_promote inbox_wait inbox_read inbox_ack <<'PY'
import sys
text = open(sys.argv[1]).read()
pos = [text.find(n) for n in sys.argv[2:]]
sys.exit(0 if all(p >= 0 for p in pos) and pos == sorted(pos) else 1)
PY
}

links_reference() { grep -q 'store-contract/references/inbox.md' "$skill/SKILL.md" && [ -f "$root/skills/store-contract/references/inbox.md" ]; }
headings_present() { for h in "## The loop" "## Held, repeated and replied returns" "## Never"; do grep -qxF "$h" "$skill/SKILL.md" || return 1; done; }
rule_start_on_started() { grep -q 'do not start' "$skill/SKILL.md" && grep -q 'queued' "$skill/SKILL.md"; }
rule_ack_after_note() { grep -q 'refused' "$skill/SKILL.md" && grep -q 'record' "$skill/SKILL.md" && grep -q 'ack' "$skill/SKILL.md"; }
rule_cancel_not_stop() { grep -q 'does not stop' "$skill/SKILL.md"; }
no_conductor() { ! grep -qi 'conductor' "$skill/SKILL.md"; }

expect "task-lead has a SKILL.md whose frontmatter name is task-lead and whose description is 1024 characters or fewer" frontmatter_ok
expect "every inbox_ tool the skill names exists in store-tools.ts" every_tool_is_real
expect "the loop names route, promote, wait, read and ack, in that order" loop_in_order
expect "the skill links the inbox reference, and the file exists" links_reference
expect "the skill has the loop, held-and-replied, and never sections" headings_present
expect "a queued task is not started until promote returns it" rule_start_on_started
expect "an ack is refused until its note is recorded" rule_ack_after_note
expect "a cancel does not stop a running worker" rule_cancel_not_stop
brief_loads_worker() { grep -q "^Load the task-worker skill and follow it.$" "$skill/SKILL.md"; }
brief_has_fields() { for f in "access: worker" "specialty:" "workerId:" "taskId:" "leadId:" "profile: store-contract/profiles/"; do grep -qF -- "$f" "$skill/SKILL.md" || { echo "  brief lacks: $f"; return 1; }; done; }
launch_names_the_tool() { grep -q 't3_thread_launch' "$skill/SKILL.md" && grep -q 'runtimeMode' "$skill/SKILL.md" && grep -q 'full-access' "$skill/SKILL.md"; }
launch_section_present() { grep -qxF "## Launching a worker" "$skill/SKILL.md"; }
expect "the brief opens with the line that loads task-worker" brief_loads_worker
expect "the brief names access, specialty, workerId, taskId, leadId and profile" brief_has_fields
expect "the launch names t3_thread_launch, runtimeMode and full-access" launch_names_the_tool
expect "the skill has a Launching a worker section" launch_section_present
expect "the skill does not name the removed conductor" no_conductor

if [ "$fails" -eq 0 ]; then echo "task-lead oracle: green"; exit 0; fi
echo "task-lead oracle: $fails check(s) failed"
exit 1
