#!/usr/bin/env bash
# Oracle for FR-015 slice 4: the store implementation and its MCP server live in the store-contract skill, and the
# evidence tools import them from there.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
for f in skills/store-contract/scripts/study-store.js skills/store-contract/scripts/store-mcp.js; do
  [ -f "$root/$f" ] || { echo "missing $f"; exit 1; }
done
for f in skills/evidence-study/scripts/study-store.js skills/evidence-study/scripts/store-mcp.js; do
  [ ! -e "$root/$f" ] || { echo "$f is still in evidence-study"; exit 1; }
done
for f in validate-run.js post-facts.js check-review.js; do
  grep -q 'store-contract/scripts/study-store.js' "$root/skills/evidence-study/scripts/$f" || { echo "$f does not import the shared store"; exit 1; }
done
node "$root/skills/store-contract/scripts/study-store.js" --self-test >/dev/null || { echo "the moved store fails its self-test"; exit 1; }
echo "store home: implementation and MCP server are in store-contract; evidence tools import them"
