#!/usr/bin/env bash
# Oracle for FR-016 slice A: each store solution has its own adapter in its own folder; the facade stays small.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
c="$root/skills/store-contract/scripts"
for f in "$c/common.js" "$root/skills/store-contract/itsaplan/adapter.js" "$root/skills/store-contract/files/adapter.js"; do
  [ -f "$f" ] || { echo "missing ${f#$root/}"; exit 1; }
done
lines=$(wc -l < "$c/study-store.js")
[ "$lines" -lt 250 ] || { echo "study-store.js is $lines lines (limit 250)"; exit 1; }
grep -q 'export function itsaplanStore' "$root/skills/store-contract/itsaplan/adapter.js" || { echo "itsaplan adapter is not exported"; exit 1; }
grep -q 'export function filesStore' "$root/skills/store-contract/files/adapter.js" || { echo "files adapter is not exported"; exit 1; }
node "$c/study-store.js" --self-test >/dev/null || { echo "self-test fails after the split"; exit 1; }
echo "solution split: itsaplan and files adapters in their folders; the facade is $lines lines"
