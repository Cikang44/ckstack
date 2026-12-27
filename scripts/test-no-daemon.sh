#!/usr/bin/env bash
# Oracle for FR-150: no server is needed. The store's MCP server writes and reads a files store on its own, with nothing
# listening and an empty home, and the daemon's files are gone.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
. "$root/scripts/lib/testenv.sh"
S="$root/skills/store-contract/scripts"
work="$(tmpdir)"; trap 'rm -rf "$work"' EXIT
fails=0
expect() { if "${@:2}" >/dev/null 2>&1; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails + 1)); fi; }
absent() { [ ! -e "$S/$1" ]; }
for f in store-daemon.ts inbox.ts store-daemon.service; do expect "$f is gone" absent "$f"; done
bun "$S/study-store.ts" --init "$work/store" >/dev/null 2>&1
call() { printf '{"jsonrpc":"2.0","id":%s,"method":"tools/call","params":{"name":"%s","arguments":%s}}\n' "$1" "$2" "$3"; }
store="{\"kind\":\"files\",\"dir\":\"$work/store\"}"
out="$( { call 1 store_append_note "{\"store\":$store,\"nodeId\":\"n1\",\"body\":\"hello-from-mcp\"}"
          call 2 store_list_notes "{\"store\":$store,\"nodeId\":\"n1\"}"; } | HOME="$work/home" bun "$S/store-mcp.ts" 2>&1 )"
printed() { printf '%s' "$out" | grep -q -- "$1"; }
expect "the server writes and reads with no daemon" printed 'hello-from-mcp'
refused() { ! printed '"isError":true'; }
expect "neither call was refused" refused
[ "$fails" -eq 0 ] && { echo "no daemon: green"; exit 0; }
printf '%s\n' "$out"
echo "no daemon: $fails check(s) failed"; exit 1
