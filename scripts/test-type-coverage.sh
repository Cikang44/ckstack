#!/usr/bin/env bash
# Every TypeScript file under skills/ is type-checked: a new file cannot be left out of tsconfig.json.
set -u
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2
checked="$(bunx tsc -p . --listFilesOnly | tr -d '\r' | tr '\\' '/')"
[ -n "$checked" ] || { echo "FAIL tsc listed no files"; exit 1; }
missing=0 total=0
for f in $(git ls-files --cached --others --exclude-standard -- 'skills/*.ts'); do
  total=$((total + 1))
  printf '%s\n' "$checked" | grep -qF "/$f" || { echo "FAIL not type-checked: $f"; missing=$((missing + 1)); }
done
[ "$missing" = 0 ] && { echo "test-type-coverage: all $total files are type-checked"; exit 0; }
echo "test-type-coverage: $missing of $total files are not type-checked"; exit 1
