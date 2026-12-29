#!/usr/bin/env bash
# Oracle: one delivery skill (delivery-core) with ck-ship's rules. The gates need a tier and require mutation at tiers
# 2 and 3, an agent cannot confirm a tier 3 frame, and nothing still points at the removed auto-deliver.
set -u
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$root/skills/delivery-core/scripts"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1: $(head -c 300 "$work/out" 2>/dev/null)"; fails=$((fails + 1)); }
want() { local name="$1" code="$2" got; shift 2; "$@" >"$work/out" 2>&1; got=$?; if [ "$got" = "$code" ]; then ok "$name"; else bad "$name (exit $got, want $code)"; fi; }

r="$work/repo"; mkdir "$r"
g() { git -C "$r" -c user.name=t -c user.email=t@example.invalid "$@"; }
g init -q -b master; echo one >"$r/a.txt"; g add -A; g commit -q -m base; base="$(g rev-parse HEAD)"; echo two >>"$r/a.txt"
gates() { python3 -I "$S/sliceloop.py" gates --no-freeze test --repo "$r" --base "$base" --declare a.txt --oracle true "$@"; }

want "gates need a tier" 2 gates
want "tier 1 passes without mutation" 0 gates --tier 1
if grep -q '"mutation".*skipped' "$work/out"; then ok "tier 1 reports the skipped mutation gate"; else bad "tier 1 reports the skipped mutation gate"; fi
want "tier 2 fails without mutation" 1 gates --tier 2
want "tier 3 fails without mutation" 1 gates --tier 3
want "tier 2 fails on a command that exits 0 with no report" 1 gates --tier 2 --mutation true
want "tier 2 fails on a failing mutation command" 1 gates --tier 2 --mutation false

frame() { # frame <tier> <confirmed by>
  cat >"$work/frame.md" <<FRAME
- **Requirement id:** FR-200
- **Problem:** p
- **Non-goals:** n
- **Success measure:** s
- **Blast radius:** tier $1
- **Tier confirmed by:** $2
FRAME
  python3 -I "$S/intake.py" frame "$work/frame.md"
}
want "an agent may confirm tier 2" 0 frame 2 "agent (rule new module), tier 2"
want "an agent may not confirm tier 3" 1 frame 3 "agent (rule payment), tier 3"
want "a person may confirm tier 3" 0 frame 3 "Jordan, tier 3"

if [ ! -e "$root/skills/auto-deliver" ]; then ok "auto-deliver is removed"; else bad "auto-deliver is still there"; fi
grep -rn "auto-deliver" "$root/skills" "$root/README.md" >"$work/out" 2>/dev/null
if [ -s "$work/out" ]; then bad "something still points at auto-deliver"; else ok "nothing points at auto-deliver"; fi
if grep -q '^RETIRED=.*auto-deliver' "$root/scripts/install.sh"; then ok "the installer retires old auto-deliver copies"; else bad "the installer does not retire auto-deliver"; fi

[ "$fails" = 0 ] && { echo "test-one-delivery-skill: all checks passed"; exit 0; }
echo "test-one-delivery-skill: $fails FAILED"; exit 1
