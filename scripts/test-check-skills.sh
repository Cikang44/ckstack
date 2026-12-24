#!/usr/bin/env bash
# Oracle for FR-014 (plan step S-017, task T-018): scripts/check-skills.py enforces the skill validator's
# frontmatter rules, and the real skills/ tree passes.
#
# Live validator: ~/.claude/skills/synced/1b86b364-50f1-4773-a3ff-9ff8f27fa313_dc245b99-6d73-4be3-996d-a9979a418618/skill-creator/scripts/quick_validate.py
#   (md5 3f5461bf0caeaf72c330b95c45460697, mtime 2026-12-10 17:54).
# Why this copy is live: it is under ~/.claude/skills/, the loaded skills directory (not .trash), and the
#   synced manifest.json lists skill-creator there. It is also the newest of the four copies that find
#   returned. The other three: two identical copies under ~/.claude/skills/.trash (same md5, deleted
#   leftovers), and one under ~/.claude/plugins/marketplaces/claude-plugins-official (17:48, not in
#   plugins/installed_plugins.json). All four apply the same five frontmatter rules this test covers; the
#   marketplace copy lacks only the nested-SKILL.md check, which is outside this task.
set -u
here="$(cd "$(dirname "$0")/.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
check="$here/scripts/check-skills.py"
tmp="$(tmpdir)"
trap 'rm -rf "$tmp"' EXIT

rep() { head -c "$2" /dev/zero | tr '\0' "$1"; } # rep <char> <count>
case_dir() { # case_dir <label>: a fresh skills directory and an empty exceptions file
  mkdir -p "$tmp/$1/skills"; echo '{}' > "$tmp/$1/exceptions.json"; echo "$tmp/$1"
}
skill() { # skill <case-dir> <skill-dir> <frontmatter line>...
  local d="$1/skills/$2"; shift 2
  mkdir -p "$d"
  { echo '---'; printf '%s\n' "$@"; echo '---'; echo '# Fixture'; } > "$d/SKILL.md"
}
expect_fail() { # expect_fail <label> <case-dir> <skill> <rule phrase>
  local out="$2/out" got
  python3 "$check" --skills-dir "$2/skills" --exceptions "$2/exceptions.json" >"$out" 2>&1
  got=$?
  [ "$got" -eq 1 ] || { echo "FAIL $1: exit $got, want 1"; cat "$out"; exit 1; }
  grep -F "FAIL $3:" "$out" | grep -qF "$4" || { echo "FAIL $1: no line names '$3' with the rule '$4'"; cat "$out"; exit 1; }
  echo "ok   $1 (exit 1, names $3 and the rule)"
}

c=$(case_dir name-too-long)
skill "$c" long-name "name: $(rep a 65)" "description: A fixture skill."
expect_fail "a 65-character name fails the 64-character rule" "$c" long-name "at most 64"

c=$(case_dir description-too-long)
skill "$c" long-description "name: long-description" "description: $(rep x 1025)"
expect_fail "a 1025-character description fails the 1024-character rule" "$c" long-description "at most 1024"

c=$(case_dir description-angle)
skill "$c" angle-description "name: angle-description" "description: Use <name> to run it."
expect_fail "a description with angle brackets fails the angle-bracket rule" "$c" angle-description "angle brackets"

c=$(case_dir compat-too-long)
skill "$c" long-compat "name: long-compat" "description: A fixture skill." "compatibility: $(rep x 501)"
expect_fail "a 501-character compatibility fails the 500-character rule" "$c" long-compat "at most 500"

c=$(case_dir name-not-string)
skill "$c" int-name "name: 123" "description: A fixture skill."
expect_fail "a non-string name fails the string-type rule" "$c" int-name "must be a string"

c=$(case_dir description-not-string)
skill "$c" list-description "name: list-description" "description: [one, two]"
expect_fail "a non-string description fails the string-type rule" "$c" list-description "must be a string"

c=$(case_dir compat-not-string)
skill "$c" int-compat "name: int-compat" "description: A fixture skill." "compatibility: 5"
expect_fail "a non-string compatibility fails the string-type rule" "$c" int-compat "must be a string"

c=$(case_dir at-the-limits)
skill "$c" at-limits "name: $(rep a 64)" "description: $(rep x 1024)" "compatibility: $(rep x 500)"
python3 "$check" --skills-dir "$c/skills" --exceptions "$c/exceptions.json" >"$c/out" 2>&1 \
  || { echo "FAIL a skill at exactly the limits: exit $?, want 0"; cat "$c/out"; exit 1; }
echo "ok   a skill at exactly the limits passes (exit 0)"

python3 "$check" >"$tmp/real" 2>&1 || { echo "FAIL the real skills tree: exit $?, want 0"; cat "$tmp/real"; exit 1; }
echo "ok   the real skills tree passes (exit 0)"
echo "all check-skills checks passed"
