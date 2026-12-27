#!/usr/bin/env bash
# Link ckstack skills into the agent skill roots that read them.
#
#   ~/.agents/skills          -> ./skills            (OMP canonical, whole dir)
#   ~/.claude/skills/<name>   -> ./skills/<name>     (Claude Code, per skill)
#
#   install.sh [--dry-run]    --dry-run prints what would change and changes nothing.
#
# Idempotent. An old copy of a ckstack skill (current or removed) is moved to <root>/skills-backup/<time>/ and
# replaced by a link; nothing is deleted. A skill this repo does not own is never touched. If ~/.agents/skills
# holds such a skill, it stays a directory and gets one link per ckstack skill.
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

DRY=0
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY=1 ;;
    *) die "unknown argument: $arg (the only one is --dry-run)" ;;
  esac
done
STAMP="$(date +%Y%m%d-%H%M%S)"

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
    if [[ $DRY == 1 ]]; then printf 'would prune %s (target gone)\n' "$entry"; continue; fi
    unlink_path "$entry"
    printf 'pruned %s -> %s (target gone)\n' "$entry" "$target"
  done
}

# Skills this repo removed or renamed, whose old copies are still ours to move out. Listed by hand: history also
# holds skills that moved to another owner (paseo*), and their installed copies are not ours.
RETIRED="conductor land auto-deliver ck-deliver task-lead task-worker"
is_retired() { [[ ! -e "$SKILLS/$1" ]] && [[ " $RETIRED " == *" $1 "* ]]; }
is_ours() { [[ -f "$SKILLS/$1/SKILL.md" ]] || is_retired "$1"; }

back_up() { # back_up <root> <path> — move <path> into <root>/skills-backup/<time>/
  local root="$1" path="$2" dest
  dest="$root/skills-backup/$STAMP"
  if [[ $DRY == 1 ]]; then printf 'would move %s to %s/\n' "$path" "$dest"; return 0; fi
  mkdir -p "$dest"
  [[ ! -e "$dest/$(basename "$path")" ]] || die "$dest/$(basename "$path") already exists"
  mv "$path" "$dest/" || die "could not move $path to $dest (is a file in it open?)"
  printf 'moved %s to %s/\n' "$path" "$dest"
}

link() { # link <target> <path> <root that receives a backup>
  local target="$1" path="$2" root="$3"
  if [[ -L "$path" ]]; then
    [[ "$(readlink "$path")" == "$target" ]] && return 0
    [[ $DRY == 1 ]] || unlink_path "$path"
  elif [[ -e "$path" ]]; then
    back_up "$root" "$path"
  fi
  if [[ $DRY == 1 ]]; then printf 'would link %s -> %s\n' "$path" "$target"; return 0; fi
  mkdir -p "$(dirname "$path")"
  make_link "$target" "$path"
  printf 'linked %s -> %s\n' "$path" "$target"
}

retire() { # retire <skills dir> <root that receives a backup> — move out copies of removed skills
  local entry
  for entry in "$1"/*; do
    [[ -d "$entry" && ! -L "$entry" ]] || continue
    if is_retired "$(basename "$entry")"; then back_up "$2" "$entry"; fi
  done
}

# The agents root is one link, unless it holds a skill this repo does not own.
link_agents() {
  local path="$AGENTS_ROOT/skills" entry dir shared=0
  if [[ -L "$path" || ! -d "$path" ]]; then link "$SKILLS" "$path" "$AGENTS_ROOT"; return; fi
  for entry in "$path"/* "$path"/.[!.]*; do
    [[ -e "$entry" || -L "$entry" ]] || continue
    is_ours "$(basename "$entry")" || shared=1
  done
  if [[ $shared == 0 ]]; then
    link "$SKILLS" "$path" "$AGENTS_ROOT"
    return
  fi
  prune "$path"
  retire "$path" "$AGENTS_ROOT"
  for dir in "$SKILLS"/*/; do
    link "$SKILLS/$(basename "$dir")" "$path/$(basename "$dir")" "$AGENTS_ROOT"
  done
}

[[ -d "$SKILLS" ]] || die "missing $SKILLS"

# OMP/native: one root symlink, since discovery is <root>/<skill>/SKILL.md.
link_agents

if [[ "$LINK_CLAUDE" == "1" ]]; then
  # Claude Code: per-skill links, because that root may also hold skills we do not own.
  # Prune before linking so a deleted skill cannot leave a link behind.
  prune "$CLAUDE_ROOT/skills"
  retire "$CLAUDE_ROOT/skills" "$CLAUDE_ROOT"
  for dir in "$SKILLS"/*/; do
    name="$(basename "$dir")"
    link "$SKILLS/$name" "$CLAUDE_ROOT/skills/$name" "$CLAUDE_ROOT"
  done
fi

if [[ $DRY == 1 ]]; then printf '\ndry run: nothing was changed\n'; exit 0; fi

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