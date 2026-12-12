#!/usr/bin/env bash
# Oracle for FR-002: each chain.py lookup block, run exactly as its SKILL.md writes it, finds chain.py.
#   copy-only install: a copy of skills/ in a plugin-cache-like directory, no CKSTACK_SKILLS, no
#     ~/.agents or ~/.claude link; SKILL_BASE is the skill's own base directory, as the host prints it.
#   symlink install: ~/.claude/skills/prd-pipeline links into the repo; SKILL_BASE unset.
# Exits 0 only if every lookup resolves in both installs.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
repo_skills="$(cd "$here/../.." && pwd)"
skills="plan-to-tasks prd-to-spec prd-pipeline spec-evolution spec-to-plan"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/cache/ckstack" "$tmp/copy-home" "$tmp/link-home/.claude/skills"
cp -r "$repo_skills" "$tmp/cache/ckstack/skills"
ln -s "$repo_skills/prd-pipeline" "$tmp/link-home/.claude/skills/prd-pipeline"

# The lookup block as written in a SKILL.md: from its comment to the "not installed" guard, then print $C.
lookup_run() { # lookup_run <skill-md> <HOME> [SKILL_BASE]
  local md="$1" home="$2" base="${3-}" script="$tmp/run.sh"
  { sed -n '/^# chain.py ships inside/,/prd-pipeline skill not installed/p' "$md"; echo 'echo "$C"'; } > "$script"
  env -i PATH="$PATH" HOME="$home" SKILL_BASE="$base" bash "$script" 2>/dev/null
}

copy_ok=0; link_ok=0; total=0
for s in $skills; do
  total=$((total + 1))
  base="$tmp/cache/ckstack/skills/$s"
  out=$(lookup_run "$base/SKILL.md" "$tmp/copy-home" "$base"); rc=$?
  if [ "$rc" -eq 0 ] && [ -f "$out" ]; then copy_ok=$((copy_ok + 1)); else echo "FAIL copy-only install: $s (exit $rc)"; fi
  out=$(lookup_run "$repo_skills/$s/SKILL.md" "$tmp/link-home"); rc=$?
  if [ "$rc" -eq 0 ] && [ -f "$out" ]; then link_ok=$((link_ok + 1)); else echo "FAIL symlink install: $s (exit $rc)"; fi
done

echo "copy-only install resolves chain.py: $copy_ok of $total"
echo "symlink install resolves chain.py:   $link_ok of $total"
[ "$copy_ok" -eq "$total" ] && [ "$link_ok" -eq "$total" ]
