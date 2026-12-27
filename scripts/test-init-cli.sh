#!/usr/bin/env bash
# Oracle for the store CLI entry point: `study-store.ts --init <dir>` creates a files store. It used to exit 0 and do
# nothing when run as a script, because the main guard compared a path with a URL pathname (Windows: /C:/...).
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
store="$here/skills/store-contract/scripts/study-store.ts"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail=0

# 1. --init creates the store folder and its marker.
bun "$store" --init "$tmp/store" >"$tmp/init.out" 2>&1
code=$?
if [ "$code" -ne 0 ] || [ ! -f "$tmp/store/study-store.json" ]; then
  echo "FAIL: --init exit $code, marker present: $([ -f "$tmp/store/study-store.json" ] && echo yes || echo no)"
  fail=1
else
  echo "ok: --init creates a files store"
fi

exit "$fail"
