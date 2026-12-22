#!/usr/bin/env bash
# Oracle for the task-worker skill: its SKILL.md names the daemon's tools by their real names, states the access rule and
# the three task states, names every hold reason the code defines, and points at a profile for each specialty it names.
set -u
root="$(cd "$(dirname "$0")/../../.." && pwd)"
skill="$root/skills/task-worker"
tools="$root/skills/store-contract/scripts/store-tools.ts"
inbox="$root/skills/store-contract/scripts/inbox.ts"
fails=0
expect() { if "${@:2}"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails + 1)); fi; }

frontmatter_ok() {
  python3 - "$skill/SKILL.md" task-worker <<'PY'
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
  local known; known="$(grep -oE 'name: "(inbox|store)_[a-z_]+"' "$tools" | sed 's/name: "//; s/"//' | sort -u)"
  local named; named="$(grep -oE '(inbox|store)_[a-z_]+' "$skill/SKILL.md" | sort -u)"
  [ -n "$named" ] || return 1
  for t in $named; do printf '%s\n' "$known" | grep -qx "$t" || { echo "  not a tool in store-tools.ts: $t"; return 1; }; done
}

every_hold_reason_is_named() {
  local reasons; reasons="$(grep -oE 'HOLD_REASONS = \[[^]]*\]' "$inbox" | grep -oE '"[a-z-]+"' | tr -d '"')"
  [ -n "$reasons" ] || return 1
  for r in $reasons; do grep -q -- "$r" "$skill/SKILL.md" || { echo "  hold reason not named: $r"; return 1; }; done
}

three_states_named() { for s in done failed held; do grep -q "\`$s\`" "$skill/SKILL.md" || return 1; done; }

profiles_exist_for_named_specialties() {
  local profiles_dir="$root/skills/store-contract/profiles"
  for name in engineer qa; do
    grep -q "^# Profile: $name\$" "$profiles_dir/$name.md" 2>/dev/null || { echo "  no profile for $name"; return 1; }
  done
  grep -q 'store-contract/profiles/' "$skill/SKILL.md"
}

access_stated_as_a_request() { grep -q 'access: worker' "$skill/SKILL.md" && grep -q 'not a guarantee' "$skill/SKILL.md"; }
never_writes_notes() { grep -q 'store_append_note' "$skill/SKILL.md" && grep -qi 'never' "$skill/SKILL.md"; }
returns_once() { grep -q 'inbox_return' "$skill/SKILL.md" && grep -qi 'once' "$skill/SKILL.md"; }
no_conductor() { ! grep -qi 'conductor' "$skill/SKILL.md"; }
headings_present() { for h in "## Steps" "## Held, failed and unreachable" "## Never"; do grep -qxF "$h" "$skill/SKILL.md" || return 1; done; }

expect "task-worker has a SKILL.md whose frontmatter name is task-worker and whose description is 1024 characters or fewer" frontmatter_ok
expect "every inbox_ or store_ tool the skill names exists in store-tools.ts" every_tool_is_real
expect "the skill names every hold reason the code defines" every_hold_reason_is_named
expect "the skill names the three task states: done, failed, held" three_states_named
expect "a profile exists for each specialty the skill names, and the skill points at the profiles folder" profiles_exist_for_named_specialties
expect "the access rule is stated as a request, not a guarantee" access_stated_as_a_request
expect "the skill says a worker never writes notes" never_writes_notes
expect "the skill says a worker returns once" returns_once
expect "the skill has the steps, held-failed-unreachable and never sections" headings_present
expect "the skill does not name the removed conductor" no_conductor

if [ "$fails" -eq 0 ]; then echo "task-worker oracle: green"; exit 0; fi
echo "task-worker oracle: $fails check(s) failed"
exit 1
