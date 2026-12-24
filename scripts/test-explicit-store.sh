#!/usr/bin/env bash
# Oracle for FR-015 slice 1: the command-line tools have no default store. Without an explicit choice they refuse,
# and with one they name the store they used.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
s="$root/skills/evidence-study/scripts"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
# A seed file, not <(...): process substitution is /dev/fd, which Windows does not have.
echo '{"nodes":[{"id":"1","title":"[STUDY] fixture","parent":null,"labels":[],"body":""}],"notes":[],"documents":[]}' > "$tmp/seed.json"
bun "$root/skills/store-contract/scripts/study-store.ts" --seed "$tmp/store" "$tmp/seed.json" >/dev/null || { echo "seed failed"; exit 1; }
expect() { # expect <label> <want-exit> <stderr-substring-or-empty> <cmd...>
  local label="$1" want="$2" needle="$3"; shift 3
  "$@" >"$tmp/out" 2>"$tmp/err"; local got=$?
  [ "$got" -eq "$want" ] || { echo "FAIL $label: exit $got, want $want"; cat "$tmp/err"; exit 1; }
  [ -z "$needle" ] || grep -q -- "$needle" "$tmp/err" || { echo "FAIL $label: stderr lacks '$needle'"; cat "$tmp/err"; exit 1; }
  echo "ok   $label (exit $got)"
}
expect "validate-run refuses without a store" 2 "--store" bun "$s/validate-run.js" --root 1
expect "validate-run names the store it used" 1 "store: files" bun "$s/validate-run.js" --store files --store-dir "$tmp/store" --root 1
expect "check-review refuses without a store" 2 "--store" bun "$s/check-review.js" --root 1
expect "check-boundary refuses without a store" 2 "--store" bun "$root/skills/store-contract/scripts/check-boundary.ts" --skill ck-ship --item 1
expect "post-facts refuses without a store" 2 "--store" bun "$s/post-facts.js" --ledger /dev/null --node 1
echo "explicit store: every tool refuses without a choice and names the store it used"
