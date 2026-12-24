#!/usr/bin/env bash
# Link ckstack skills into the agent skill roots that read them.
#
#   ~/.agents/skills          -> ./skills            (OMP canonical, whole dir)
#   ~/.claude/skills/<name>   -> ./skills/<name>     (Claude Code, per skill)
#
# Idempotent. Refuses to replace a real directory that is not already a link
# into this repo, so a stray local skill never disappears silently.
#
# On Windows, `ln -s` in Git Bash silently makes a plain copy unless developer mode
# or admin is on, so directory links are made as junctions (no admin needed).
# Every link is checked after it is made; a copy is a hard error, not a success.
#
# Set CKSTACK_SKIP_DEPS=1 to skip `bun install --frozen-lockfile` at the repo root.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKILLS="$REPO/skills"
AGENTS_ROOT="${AGENTS_ROOT:-$HOME/.agents}"
CLAUDE_ROOT="${CLAUDE_ROOT:-$HOME/.claude}"
LINK_CLAUDE="${LINK_CLAUDE:-1}"

die() { printf 'install: %s\n' "$*" >&2; exit 1; }

is_windows() { case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) return 0 ;; esac; return 1; }

make_link() { # make_link <target> <path> — the path must not exist
  local target="$1" path="$2"
  if is_windows; then
    local wt wp
    wt="$(cygpath -w "$target")"; wp="$(cygpath -w "$path")"
    # Escape single quotes for the PowerShell string literals.
    powershell.exe -NoProfile -NonInteractive -Command \
      "New-Item -ItemType Junction -Path '${wp//\'/\'\'}' -Target '${wt//\'/\'\'}' | Out-Null" \
      || die "could not create junction $path -> $target"
  else
    ln -s "$target" "$path"
  fi
  [[ -L "$path" ]] || die "$path is not a link after linking to $target (a copy would be silently stale)"
}

unlink_path() { # unlink_path <path> — removes only the link, never the contents it points to
  local path="$1"
  if is_windows && [[ -d "$path" ]]; then
    # rmdir without /S removes a junction and refuses a non-empty directory.
    cmd.exe //c rmdir "$(cygpath -w "$path")" >/dev/null || die "could not remove junction $path"
  else
    rm "$path"
  fi
}

link() { # link <target> <path>
  local target="$1" path="$2"
  if [[ -L "$path" ]]; then
    [[ "$(readlink "$path")" == "$target" ]] && return 0
    unlink_path "$path"
  elif [[ -e "$path" ]]; then
    die "$path exists and is not a link; move it aside first"
  fi
  mkdir -p "$(dirname "$path")"
  make_link "$target" "$path"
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
    unlink_path "$entry"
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

# Skills run their scripts from this repo, so the repo's dependencies must be installed here.
# (A skill copied elsewhere cannot resolve drizzle-orm; the repo root can.)
if [[ "${CKSTACK_SKIP_DEPS:-0}" != "1" ]]; then
  if command -v bun >/dev/null 2>&1; then
    (cd "$REPO" && bun install --frozen-lockfile) || die "bun install --frozen-lockfile failed in $REPO"
  else
    printf 'note: bun not found; install bun, then run "bun install --frozen-lockfile" in %s\n' "$REPO" >&2
  fi
fi