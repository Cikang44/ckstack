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

prune() { # prune <root> — remove links into this repo whose target is gone
  local root="$1"
  [[ -d "$root" ]] || return 0
  local entry target
  for entry in "$root"/*; do
    [[ -L "$entry" ]] || continue
    target="$(readlink "$entry")"
    # Only links this repo owns. Another repo's dangling link is not ours to delete.
    [[ "$target" == "$SKILLS/"* ]] || continue
    [[ -e "$target" ]] && continue
    rm "$entry"
    printf 'pruned %s -> %s (target gone)\n' "$entry" "$target"
  done
}

[[ -d "$SKILLS" ]] || die "missing $SKILLS"

# OMP/native: one root symlink, since discovery is <root>/<skill>/SKILL.md.
link "$SKILLS" "$AGENTS_ROOT/skills"

if [[ "$LINK_CLAUDE" == "1" ]]; then
  # Claude Code: per-skill links, because that root may also hold skills we do not own.
  # Prune before linking so a deleted skill cannot leave a link behind.
  prune "$CLAUDE_ROOT/skills"
  for dir in "$SKILLS"/*/; do
    name="$(basename "$dir")"
    link "$SKILLS/$name" "$CLAUDE_ROOT/skills/$name"
  done
fi

# Report anything the agent roots see that this repo does not own. `-L` is tested first
# because a dangling symlink fails `-e` while still being visible to the agent.
for root in "$AGENTS_ROOT/skills" "$CLAUDE_ROOT/skills"; do
  [[ -d "$root" ]] || continue
  for entry in "$root"/*; do
    name="$(basename "$entry")"
    if [[ -L "$entry" && ! -e "$entry" ]]; then
      printf 'note: %s is a dangling link (target gone)\n' "$entry"
    elif [[ ! -e "$entry" ]]; then
      continue
    elif [[ ! -e "$SKILLS/$name" ]]; then
      printf 'note: %s is not in ckstack\n' "$entry"
    fi
  done
done

printf '\ndone: %s skills linked from %s\n' "$(find "$SKILLS" -maxdepth 2 -name SKILL.md | wc -l)" "$SKILLS"