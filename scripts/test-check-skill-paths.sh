#!/usr/bin/env bash
# Oracle for scripts/check-skill-paths.py (APIPE-353): a dead path in a skill document is a failure; a live one passes;
# the repo itself has no dead path.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
checker="$root/scripts/check-skill-paths.py"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail=0

check() { # check <name> <expected exit> <command...>
  local name="$1" want="$2"; shift 2
  local out; out="$("$@" 2>&1)"; local got=$?
  if [ "$got" -eq "$want" ]; then echo "ok   $name (exit $got)"; else echo "FAIL $name: want exit $want, got $got"; echo "$out"; fail=1; fi
}

# Fixture with a live path and a dead one, named from a skill document.
mkdir -p "$tmp/dead/skills/demo/scripts" "$tmp/dead/scripts"
echo "x" > "$tmp/dead/skills/demo/scripts/real.py"
printf 'See `skills/demo/scripts/real.py` and `skills/demo/scripts/gone.py`.\n' > "$tmp/dead/skills/demo/SKILL.md"
check "a dead path in a skill document fails the checker" 1 python3 "$checker" --root "$tmp/dead"
out="$(python3 "$checker" --root "$tmp/dead" 2>&1)"
case "$out" in *"MISSING skills/demo/SKILL.md:1: skills/demo/scripts/gone.py"*) echo "ok   the dead path is named with its file and line";;
  *) echo "FAIL the dead path is not named: $out"; fail=1;; esac

# Fixture where every path resolves, including one relative to the skill folder.
mkdir -p "$tmp/live/skills/demo/scripts" "$tmp/live/scripts"
echo "x" > "$tmp/live/skills/demo/scripts/real.py"
echo "x" > "$tmp/live/scripts/tool.sh"
printf 'Run `scripts/real.py` (skill-relative) and `skills/demo/scripts/real.py`, plus `scripts/tool.sh`.\n' > "$tmp/live/skills/demo/SKILL.md"
check "live paths, skill-relative included, pass" 0 python3 "$checker" --root "$tmp/live"

# Git revision citations and wildcards are not working-tree paths.
mkdir -p "$tmp/cite/skills/demo"
printf 'Cited at HEAD:skills/gone/SKILL.md and a pattern skills/*/scripts/test-*.sh.\n' > "$tmp/cite/skills/demo/SKILL.md"
check "HEAD: citations and wildcards are skipped" 0 python3 "$checker" --root "$tmp/cite"

# A .json path is checked as .json. The extension alternation listed js before json, so a live config.json was read as
# config.js and reported missing, and a dead gone.json was named as gone.js.
mkdir -p "$tmp/json/skills/demo"
echo '{}' > "$tmp/json/skills/demo/config.json"
printf 'The contract is `skills/demo/config.json`.\n' > "$tmp/json/skills/demo/SKILL.md"
check "a live .json path passes (not read as .js)" 0 python3 "$checker" --root "$tmp/json"
printf 'See `skills/demo/config.json` and `skills/demo/gone.json`.\n' > "$tmp/json/skills/demo/SKILL.md"
out="$(python3 "$checker" --root "$tmp/json" 2>&1)"
case "$out" in *"skills/demo/gone.json"*) echo "ok   a dead .json path is named in full";;
  *) echo "FAIL a dead .json path is not named in full: $out"; fail=1;; esac

# The repo itself.
check "the repository has no dead skill path" 0 python3 "$checker" --root "$root"

exit "$fail"
