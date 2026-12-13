#!/usr/bin/env bash
# Oracle for FR-003 (S-006): the store oracles invoke bun, not node, and every one of them passes on bun.
# Part 1 fails if a listed oracle still calls node as a command. Part 2 runs each oracle with bun first on PATH
# and a node stub that fails loudly, so a node call anywhere in an oracle's process tree also fails the check.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
oracles=()
# Every oracle in the repository, not a fixed list: a new oracle must not escape the runtime check.
for f in scripts/test-*.sh skills/*/scripts/test-*.sh; do
  [ "$(basename "$f")" = "test-runtime.sh" ] && continue
  oracles+=("$f")
done
fail=0

# Part 1: node as a command. Command position: line start, after $( ( | & ; { or a quote, or after env -u VAR.
# A word followed by = (a Python or JS name such as node = lambda) is not a command.
pat='(^|[|&;{(]|\$\(|"|-u [A-Z_]+)[[:space:]]*node[[:space:]]+[^=[:space:]]'
for f in "${oracles[@]}"; do
  [ -f "$root/$f" ] || { echo "FAIL missing oracle $f"; fail=1; continue; }
  hits="$(grep -nE "$pat" "$root/$f" | grep -vE '^[0-9]+:[[:space:]]*#' || true)"
  if [ -n "$hits" ]; then
    echo "FAIL $f still invokes node:"
    printf '%s\n' "$hits"
    fail=1
  fi
done
[ "$fail" -eq 0 ] || { echo "runtime: node is still invoked by a listed oracle"; exit 1; }
echo "ok   no listed oracle invokes node"

# Part 2: run every listed oracle on bun. The node stub sits after bun, so bun wins and node fails loudly.
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/node-stub"
printf '%s\n' '#!/usr/bin/env bash' 'echo "node invoked: $*" >&2' 'exit 97' >"$tmp/node-stub/node"
chmod +x "$tmp/node-stub/node"
bun_bin="$(dirname "$(command -v bun)" 2>/dev/null || true)"
[ -n "$bun_bin" ] && [ -x "$bun_bin/bun" ] || { echo "FAIL bun is not on PATH"; exit 1; }
runtime_path="$bun_bin:$tmp/node-stub:$PATH"
[ "$(PATH="$runtime_path" command -v bun)" = "$bun_bin/bun" ] || { echo "FAIL bun is not first on PATH"; exit 1; }
[ "$(PATH="$runtime_path" command -v node)" = "$tmp/node-stub/node" ] || { echo "FAIL node stub is not in place"; exit 1; }

# Oracles excluded from the bun run (Part 2 only; Part 1 still scans them). Each exclusion is named with its reason.
#   test-type-gate.sh: runs tsc, a Node-shebang dev tool, which the node stub would block; the store code is not involved.
#   test-store-details-moved.sh: a one-time check that greps the whole repo, including the spec files that name it;
#     it is deleted by the one-time-check replacement (T-005), so it is excluded only until then.
#   test-oracle-count.sh, test-suite-time.sh: measurement checks that run the whole suite; they recurse through run-all-tests.sh.
excluded=(scripts/test-type-gate.sh scripts/test-store-details-moved.sh scripts/test-oracle-count.sh scripts/test-suite-time.sh)
is_excluded() { local e; for e in "${excluded[@]}"; do [ "$1" = "$e" ] && return 0; done; return 1; }

passed=0
for f in "${oracles[@]}"; do
  if is_excluded "$f"; then echo "skip $f (excluded from the bun run; see the header of this check)"; continue; fi
  out="$(cd "$root" && env PATH="$runtime_path" bash "$root/$f" 2>&1)"
  rc=$?
  if [ "$rc" -eq 0 ]; then
    passed=$((passed + 1))
    echo "ok   $f (bun $(bun --version))"
  else
    echo "FAIL $f (exit $rc)"
    printf '%s\n' "$out" | tail -n 20
    fail=1
  fi
done
[ "$fail" -eq 0 ] || { echo "runtime: $((${#oracles[@]} - passed)) of ${#oracles[@]} oracles failed on bun"; exit 1; }
echo "runtime: ${passed} of ${#oracles[@]} oracles pass on bun; no listed oracle invokes node"
