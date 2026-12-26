#!/usr/bin/env bash
# Oracle for FR-135: SECURITY.md names the private route, the supported version and the next step.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
md="$root/SECURITY.md"
fails=0
expect() { if grep -q "$2" "$md" 2>/dev/null; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails + 1)); fi; }
expect "names the private route" 'Report a vulnerability\*\*'
expect "names the supported version" '^## Supported version'
expect "says what happens next" '^## What happens next'
[ "$fails" -eq 0 ] && { echo "security policy: green"; exit 0; }
echo "security policy: $fails check(s) failed"; exit 1
