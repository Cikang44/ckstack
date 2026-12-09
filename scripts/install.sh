#!/usr/bin/env bash
# Link ckstack skills into the agent skill roots that read them.
#
#   ~/.agents/skills          -> ./skills            (OMP canonical, whole dir)
#   ~/.claude/skills/<name>   -> ./skills/<name>     (Claude Code, per skill)
#
# Idempotent. Refuses to replace a real directory that is not already a symlink
# into this repo, so a stray local skill never disappears silently.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKILLS="$REPO/skills"
AGENTS_ROOT="${AGENTS_ROOT:-$HOME/.agents}"
CLAUDE_ROOT="${CLAUDE_ROOT:-$HOME/.claude}"
LINK_CLAUDE="${LINK_CLAUDE:-1}"

die() { printf 'install: %s\n' "$*" >&2; exit 1; }

link() { # link <target> <path>
  local target="$1" path="$2"
  if [[ -L "$path" ]]; then
    [[ "$(readlink "$path")" == "$target" ]] && return 0
    rm "$path"
  elif [[ -e "$path" ]]; then
    die "$path exists and is not a symlink; move it aside first"
  fi
  mkdir -p "$(dirname "$path")"
  ln -s "$target" "$path"
  printf 'linked %s -> %s\n' "$path" "$target"
}

[[ -d "$SKILLS" ]] || die "missing $SKILLS"

# OMP/native: one root symlink, since discovery is <root>/<skill>/SKILL.md.
link "$SKILLS" "$AGENTS_ROOT/skills"

if [[ "$LINK_CLAUDE" == "1" ]]; then
  # Claude Code: per-skill links, because that root may also hold skills we do not own.
  for dir in "$SKILLS"/*/; do
    name="$(basename "$dir")"
    link "$SKILLS/$name" "$CLAUDE_ROOT/skills/$name"
  done
fi

# Report anything the agent roots see that this repo does not own.
for root in "$AGENTS_ROOT/skills" "$CLAUDE_ROOT/skills"; do
  [[ -d "$root" ]] || continue
  for dir in "$root"/*/; do
    name="$(basename "$dir")"
    [[ -e "$SKILLS/$name" ]] || printf 'note: %s is not in ckstack\n' "$root/$name"
  done
done

printf '\ndone: %s skills linked from %s\n' "$(find "$SKILLS" -maxdepth 2 -name SKILL.md | wc -l)" "$SKILLS"