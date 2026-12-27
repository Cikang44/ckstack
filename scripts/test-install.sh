#!/usr/bin/env bash
# install.sh must create real links (symlink or, on Windows, junction) into the agent roots,
# never a plain copy. Runs against scratch roots only, never the real ~/.agents or ~/.claude.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL="$REPO/scripts/install.sh"
T="$(mktemp -d)"
fail=0

is_windows() { case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) return 0 ;; esac; return 1; }

ok()   { printf 'ok: %s\n' "$*"; }
bad()  { printf 'FAIL: %s\n' "$*"; fail=1; }

# Remove links without following them: a junction's contents belong to the repo.
cleanup() {
  local p
  while IFS= read -r p; do
    if is_windows; then
      cmd.exe //c rmdir "$(cygpath -w "$p")" >/dev/null 2>&1
    else
      rm "$p"
    fi
  done < <(find "$T" -type l 2>/dev/null)
  # If a link survived, do not recurse into scratch: it may point into the repo.
  if [[ -z "$(find "$T" -type l 2>/dev/null)" ]]; then rm -rf "$T"; else printf 'warning: left %s (links remain)\n' "$T" >&2; fi
  # Safety net: the repo's skills must still be there.
  [[ -f "$REPO/skills/store-contract/SKILL.md" ]] || printf 'FAIL: repo skills damaged\n' >&2
}
trap cleanup EXIT

export CKSTACK_SKIP_DEPS=1

# 1. A fresh install creates real links.
AGENTS_ROOT="$T/agents" CLAUDE_ROOT="$T/claude" bash "$INSTALL" >"$T/out1.txt" 2>&1
rc=$?
if [[ $rc == 0 ]]; then ok "install exits 0 on fresh roots"; else bad "install exit $rc"; cat "$T/out1.txt"; fi

if [[ -L "$T/agents/skills" ]]; then ok "agents root is a link"; else bad "agents root is a copy, not a link"; fi

n=0; missing=0
for dir in "$REPO"/skills/*/; do
  name="$(basename "$dir")"; n=$((n + 1))
  [[ -L "$T/claude/skills/$name" ]] || { missing=$((missing + 1)); printf '  not a link: %s\n' "$T/claude/skills/$name"; }
done
if [[ $missing == 0 && $n -gt 0 ]]; then ok "all $n claude skills are links"; else bad "$missing of $n claude skills are not links"; fi

if [[ -f "$T/claude/skills/store-contract/SKILL.md" ]]; then ok "linked skill resolves through the link"; else bad "linked skill does not resolve"; fi

# 2. A second run is idempotent and keeps the links.
AGENTS_ROOT="$T/agents" CLAUDE_ROOT="$T/claude" bash "$INSTALL" >"$T/out2.txt" 2>&1
rc=$?
if [[ $rc == 0 && -L "$T/agents/skills" && -L "$T/claude/skills/store-contract" ]]; then
  ok "second run is idempotent and keeps links"
else
  bad "second run exit $rc or links lost"; cat "$T/out2.txt"
fi

# 3. An old copy of a ckstack skill is moved to a backup and replaced by a link.
mkdir -p "$T/c3/claude/skills/store-contract" "$T/c3/claude/skills/conductor" "$T/c3/claude/skills/mine"
echo old >"$T/c3/claude/skills/store-contract/marker"
echo old >"$T/c3/claude/skills/conductor/SKILL.md"
echo keep >"$T/c3/claude/skills/mine/SKILL.md"
mkdir -p "$T/c3/claude/skills/paseo"; echo keep >"$T/c3/claude/skills/paseo/SKILL.md"

# A dry run first: it names what would happen and changes nothing.
AGENTS_ROOT="$T/c3/agents" CLAUDE_ROOT="$T/c3/claude" bash "$INSTALL" --dry-run >"$T/out-dry.txt" 2>&1
rc=$?
if [[ $rc == 0 && -f "$T/c3/claude/skills/store-contract/marker" && ! -L "$T/c3/claude/skills/store-contract" \
      && ! -e "$T/c3/agents" && ! -e "$T/c3/claude/skills-backup" ]] && grep -q "would move" "$T/out-dry.txt"; then
  ok "dry run changes nothing"
else
  bad "dry run exit $rc or changed something"; head -5 "$T/out-dry.txt"
fi

AGENTS_ROOT="$T/c3/agents" CLAUDE_ROOT="$T/c3/claude" bash "$INSTALL" >"$T/out3.txt" 2>&1
rc=$?
if [[ $rc == 0 && -L "$T/c3/claude/skills/store-contract" ]]; then ok "an old copy is replaced by a link"; else bad "old copy not replaced (exit $rc)"; tail -3 "$T/out3.txt"; fi
if compgen -G "$T/c3/claude/skills-backup/*/store-contract/marker" >/dev/null; then ok "the old copy is in the backup"; else bad "the old copy has no backup"; fi
if [[ ! -e "$T/c3/claude/skills/conductor" ]] && compgen -G "$T/c3/claude/skills-backup/*/conductor" >/dev/null; then
  ok "a copy of a removed ckstack skill is moved out"
else
  bad "the removed skill's copy is still installed"
fi
if [[ -d "$T/c3/claude/skills/mine" && ! -L "$T/c3/claude/skills/mine" ]]; then ok "another skill is not touched"; else bad "another skill was touched"; fi
if [[ -d "$T/c3/claude/skills/paseo" && ! -L "$T/c3/claude/skills/paseo" ]]; then ok "a skill ckstack gave up (paseo) is not touched"; else bad "paseo was moved"; fi

before="$(ls "$T/c3/claude/skills-backup" 2>/dev/null | wc -l)"
sleep 1
AGENTS_ROOT="$T/c3/agents" CLAUDE_ROOT="$T/c3/claude" bash "$INSTALL" >"$T/out3b.txt" 2>&1
rc=$?
if [[ $rc == 0 && "$(ls "$T/c3/claude/skills-backup" 2>/dev/null | wc -l)" == "$before" ]]; then ok "a second run makes no new backup"; else bad "second run exit $rc or new backup"; fi

# 4. An agents root that holds only ckstack copies becomes one link.
mkdir -p "$T/c4/agents/skills/ck-ship" "$T/c4/agents/skills/conductor"
echo old >"$T/c4/agents/skills/ck-ship/marker"
AGENTS_ROOT="$T/c4/agents" CLAUDE_ROOT="$T/c4/claude" bash "$INSTALL" >"$T/out4.txt" 2>&1
rc=$?
if [[ $rc == 0 && -L "$T/c4/agents/skills" ]] && compgen -G "$T/c4/agents/skills-backup/*/skills/ck-ship/marker" >/dev/null; then
  ok "an agents root of copies is backed up and linked"
else
  bad "agents root of copies not replaced (exit $rc)"; tail -3 "$T/out4.txt"
fi

# 5. An agents root that also holds another skill stays a directory, with one link per ckstack skill.
mkdir -p "$T/c5/agents/skills/ck-ship" "$T/c5/agents/skills/mine"
echo keep >"$T/c5/agents/skills/mine/SKILL.md"
AGENTS_ROOT="$T/c5/agents" CLAUDE_ROOT="$T/c5/claude" bash "$INSTALL" >"$T/out5.txt" 2>&1
rc=$?
if [[ $rc == 0 && ! -L "$T/c5/agents/skills" && -L "$T/c5/agents/skills/ck-ship" && -L "$T/c5/agents/skills/deliver-roles" \
      && -d "$T/c5/agents/skills/mine" && ! -L "$T/c5/agents/skills/mine" ]]; then
  ok "a shared agents root gets per-skill links and keeps the other skill"
else
  bad "shared agents root handled wrongly (exit $rc)"; tail -3 "$T/out5.txt"
fi

# 6. A script run through an installed link, from another directory, finds its imports.
mkdir -p "$T/elsewhere"
(cd "$T/elsewhere" && bun "$T/claude/skills/store-contract/scripts/check-study.ts" >"$T/out6.txt" 2>&1)
if grep -qiE "cannot find (module|package)|module not found" "$T/out6.txt"; then bad "an installed script cannot resolve its imports"; head -3 "$T/out6.txt"; else ok "an installed script runs from another directory"; fi
(cd "$T/elsewhere" && python3 -I "$T/claude/skills/delivery-core/scripts/intake.py" classify --kind task "add a button" >"$T/out7.txt" 2>&1)
if grep -q '"' "$T/out7.txt" && ! grep -q Traceback "$T/out7.txt"; then ok "an installed Python script runs from another directory"; else bad "installed Python script failed"; head -3 "$T/out7.txt"; fi

if [[ $fail == 0 ]]; then echo "test-install: all checks passed"; else echo "test-install: FAILED"; fi
exit $fail
