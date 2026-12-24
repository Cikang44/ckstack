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
  local p left=0
  for p in "$T/agents/skills" "$T"/claude/skills/* "$T"/claude2/skills/*; do
    [[ -L "$p" ]] || continue
    if is_windows; then
      cmd.exe //c rmdir "$(cygpath -w "$p")" >/dev/null 2>&1 || left=1
    else
      rm "$p"
    fi
  done
  # If a link survived, do not recurse into scratch: it may point into the repo.
  if [[ $left == 0 ]]; then rm -rf "$T"; else printf 'warning: left %s (links remain)\n' "$T" >&2; fi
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

# 3. A real directory in the way is refused, not replaced.
mkdir -p "$T/claude2/skills/store-contract"
AGENTS_ROOT="$T/agents2" CLAUDE_ROOT="$T/claude2" bash "$INSTALL" >"$T/out3.txt" 2>&1
rc=$?
if [[ $rc != 0 && -d "$T/claude2/skills/store-contract" && ! -L "$T/claude2/skills/store-contract" ]]; then
  ok "real directory in the way is refused"
else
  bad "real directory was not refused (exit $rc)"
fi

if [[ $fail == 0 ]]; then echo "test-install: all checks passed"; else echo "test-install: FAILED"; fi
exit $fail
