#!/usr/bin/env bash
# Oracle for the store CLI entry points: `study-store.ts --init <dir>` creates a files store, and
# `inbox.ts` with no command prints its usage and exits non-zero. Both used to exit 0 and do nothing
# when run as a script, because the main guard compared a path with a URL pathname (Windows: /C:/...).
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
store="$here/skills/store-contract/scripts/study-store.ts"
inbox="$here/skills/store-contract/scripts/inbox.ts"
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

# 2. inbox.ts with no command is a usage error, not a silent success.
bun "$inbox" >"$tmp/inbox.out" 2>&1
code=$?
if [ "$code" -eq 0 ] || [ ! -s "$tmp/inbox.out" ]; then
  echo "FAIL: inbox.ts with no command exit $code, output bytes $(wc -c <"$tmp/inbox.out")"
  fail=1
else
  echo "ok: inbox.ts with no command prints usage and exits $code"
fi

exit "$fail"
