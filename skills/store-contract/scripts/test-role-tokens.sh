#!/usr/bin/env bash
# FR-118 (S-015): the daemon issues two tokens, one per role (lead and worker), each in a mode 600 file in its home. A call's
# role is the role of the token it presents, read on each request; the access a call declares does not decide it. A rotation
# replaces one role's token, leaves the other alone, and takes effect on the next request with no restart. A home that has
# only the old `token` file keeps that token as the lead token. The shim takes its token file from --token-file. No token is
# ever printed, and a token issued to no role is refused.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
daemon="$here/skills/store-contract/scripts/store-daemon.ts"
shim="$here/skills/store-contract/scripts/store-mcp.ts"
tmp="$(tmpdir)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT
fails=0
expect() { if "${@:2}"; then echo "ok:   $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }
json_is() { python3 -I -c 'import json, sys; d = json.load(open(sys.argv[1])); sys.exit(0 if eval(sys.argv[2]) else 1)' "$1" "$2" 2>/dev/null; }
ok_call() { json_is "$1" "'result' in d and not d['result'].get('isError')"; }
refused_by_role() { json_is "$1" "'result' not in d and d.get('error', {}).get('code') == -32001 and 'inbox_return' in d['error']['message']"; }
notes_are() { json_is "$1" "len(json.loads(d['result']['content'][0]['text'])['notes']) == $2"; }
mode_600() { private_as "$1" 600; }   # private to the owner: mode 600 on POSIX, an owner-only ACL on Windows
same_file() { cmp -s "$1" "$2"; }
differs() { ! cmp -s "$1" "$2"; }
clean() { ! leaks_to "$1"; } # clean <file>: no token, old or new, of either role, appears in it
leaks_to() { # leaks_to <file>: true when any token this test has seen appears in the file
  local t
  for t in $(cat "$home/lead-token" "$home/worker-token" "$tmp/lead-before" "$tmp/worker-before" "$tmp/legacy-token" 2>/dev/null); do grep -qF -- "$t" "$1" && return 0; done
  return 1
}
start() { # start <home> <log>: starts the daemon on the home, and waits until it listens or exits
  CKSTACK_DAEMON_HOME="$1" bun "$daemon" >"$2" 2>&1 &
  local pid=$!
  for _ in $(seq 200); do grep -q "listening on" "$2" && return 0; kill -0 "$pid" 2>/dev/null || return 1; sleep 0.1; done
  return 1
}
port_of() { sed -n 's/.*listening on [0-9.]*:\([0-9]*\).*/\1/p' "$1"; }
rotate() { CKSTACK_DAEMON_HOME="$home" timeout 30 bun "$daemon" rotate "$1" >"$tmp/rotate-$1.out" 2>&1; }
n=0
S=""
post() { # post <token> <tool> <arguments JSON>: one tools/call to /mcp on $port, presenting that token; reply in $reply, status in $S
  n=$((n + 1)); reply="$tmp/reply$n.json"
  local body; body="$(printf '{"jsonrpc":"2.0","id":%s,"method":"tools/call","params":{"name":"%s","arguments":%s}}' "$n" "$2" "$3")"
  S="$(curl -s --max-time 15 -o "$reply" -w '%{http_code}' -X POST -H "Authorization: Bearer $1" -H "Content-Type: application/json" --data-binary "$body" "http://127.0.0.1:$port/mcp")"
}
# LF bytes: print() writes CRLF on Windows, and a token file compared byte for byte would differ.
random_token() { python3 -I -c 'import secrets, sys; sys.stdout.buffer.write((secrets.token_hex(32) + "\n").encode())'; }

# The fixture: node 3 holds one note, and the daemon serves it as a files store.
store_dir="$tmp/store"
echo '{"nodes":[{"id":"1","title":"[STUDY] role fixture","parent":null,"labels":[],"body":""},{"id":"3","title":"[LEDGER] Facts","parent":"1","labels":["ledger"],"body":""}],"notes":[{"nodeId":"3","id":"3-1","body":"**F1.1** seeded","replyTo":null}],"documents":[]}' > "$tmp/seed.json"
bun "$here/skills/store-contract/scripts/study-store.ts" --seed "$store_dir" "$tmp/seed.json" >/dev/null 2>&1 || { echo "FAIL: could not seed the fixture store"; exit 1; }
store="{\"kind\":\"files\",\"dir\":\"$store_dir\"}"

# 1. An empty home: the start writes the two role token files and token, and token holds the lead token.
home="$tmp/home"; mkdir -p "$home"; echo '{"port": 0}' > "$home/config.json"
start "$home" "$tmp/d.log" || { echo "FAIL: the daemon did not start on an empty home"; cat "$tmp/d.log"; exit 1; }
port="$(port_of "$tmp/d.log")"
expect "the start writes lead-token, worker-token and token, each mode 600" mode_600 "$home/lead-token"
expect "worker-token is mode 600" mode_600 "$home/worker-token"
expect "token is mode 600" mode_600 "$home/token"
expect "token holds the lead token: the two files are the same" same_file "$home/token" "$home/lead-token"
expect "the lead token and the worker token differ" differs "$home/lead-token" "$home/worker-token"
expect "the start log names no token" clean "$tmp/d.log"

lead="$(cat "$home/lead-token")"; worker="$(cat "$home/worker-token")"
post "$lead" store_list_notes "{\"store\":$store,\"nodeId\":\"3\"}"
expect "the lead token reads the store" ok_call "$reply"
expect "the seeded note is the only one before the writes" notes_are "$reply" 1

# 2. The role is the token's. The worker token is refused each lead write, whatever access the call declares.
post "$worker" store_append_note "{\"store\":$store,\"nodeId\":\"3\",\"body\":\"**F9.1** a worker's note\",\"access\":\"lead\"}"
expect "the worker token is refused a lead write with access lead declared" refused_by_role "$reply"
post "$worker" store_append_note "{\"store\":$store,\"nodeId\":\"3\",\"body\":\"**F9.2** a worker's note with no access\"}"
expect "the worker token is refused a lead write with no access declared" refused_by_role "$reply"
post "$lead" store_append_note "{\"store\":$store,\"access\":\"worker\",\"nodeId\":\"3\",\"body\":\"**F1.2** a lead token with a declared worker access\"}"
expect "the lead token is accepted with access worker declared: the token decides the role" ok_call "$reply"
post "$worker" store_list_notes "{\"store\":$store,\"nodeId\":\"3\"}"
expect "the worker token reads the store" ok_call "$reply"
expect "after the refused writes and the lead write, node 3 holds two notes" notes_are "$reply" 2
random="$(random_token)"
post "$random" store_list_notes "{\"store\":$store,\"nodeId\":\"3\"}"
expect "a token issued to no role is refused with HTTP 401" [ "$S" = 401 ]

# 3. The shim takes its token file from --token-file. A worker registration is refused a lead write; a lead one is not.
shim_run() { # shim_run <out> [args]: one store_append_note line through the shim, with the arguments after <out> as its flags
  local out="$1"; shift
  printf '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"store_append_note","arguments":{"store":%s,"nodeId":"3","body":"**F1.6** through the shim"}}}\n' "$store" \
    | CKSTACK_DAEMON_HOME="$home" timeout 30 bun "$shim" "$@" >"$out" 2>"$out.err"
}
shim_run "$tmp/shim-worker.json" --token-file "$home/worker-token"
expect "a shim registered with the worker token file is refused a lead write, and the message names inbox_return" refused_by_role "$tmp/shim-worker.json"
shim_run "$tmp/shim-default.json"
expect "a shim with no --token-file uses the home's token file, the lead token, and appends" ok_call "$tmp/shim-default.json"
shim_run "$tmp/shim-lead.json" --token-file "$home/lead-token"
expect "a shim registered with the lead token file appends" ok_call "$tmp/shim-lead.json"
post "$lead" store_list_notes "{\"store\":$store,\"nodeId\":\"3\"}"
expect "the refused worker shim wrote nothing: node 3 holds seeded, the lead write, and two lead shim appends (four)" notes_are "$reply" 4

# 4. Rotation: one role's token is replaced, the other is left alone, and the replaced token is refused with no restart.
cp "$home/lead-token" "$tmp/lead-before"; cp "$home/worker-token" "$tmp/worker-before"
old_worker="$(cat "$tmp/worker-before")"
expect "rotate worker succeeds" rotate worker
expect "rotate worker changes the worker token file" differs "$home/worker-token" "$tmp/worker-before"
expect "rotate worker leaves the lead token file alone" same_file "$home/lead-token" "$tmp/lead-before"
expect "rotate worker leaves token equal to the lead token" same_file "$home/token" "$tmp/lead-before"
expect "the rotate output names no token" clean "$tmp/rotate-worker.out"
cp "$home/worker-token" "$tmp/worker-mid"
new_worker="$(cat "$home/worker-token")"
post "$old_worker" store_list_notes "{\"store\":$store,\"nodeId\":\"3\"}"
expect "the replaced worker token is refused on the next request, with no restart" [ "$S" = 401 ]
post "$new_worker" store_list_notes "{\"store\":$store,\"nodeId\":\"3\"}"
expect "the new worker token is accepted on the next request" ok_call "$reply"

expect "rotate lead succeeds" rotate lead
expect "rotate lead changes the lead token file" differs "$home/lead-token" "$tmp/lead-before"
expect "rotate lead makes token equal to the new lead token" same_file "$home/token" "$home/lead-token"
expect "rotate lead leaves the worker token file alone" same_file "$home/worker-token" "$tmp/worker-mid"
expect "the rotate lead output names no token" clean "$tmp/rotate-lead.out"
new_lead="$(cat "$home/lead-token")"
post "$(cat "$tmp/lead-before")" store_list_notes "{\"store\":$store,\"nodeId\":\"3\"}"
expect "the replaced lead token is refused on the next request" [ "$S" = 401 ]
post "$new_lead" store_list_notes "{\"store\":$store,\"nodeId\":\"3\"}"
expect "the new lead token is accepted" ok_call "$reply"
post "$new_worker" store_list_notes "{\"store\":$store,\"nodeId\":\"3\"}"
expect "the worker token is still accepted after the lead rotation" ok_call "$reply"

# rotate refuses a role it does not know, and a home with no tokens to rotate.
bad_role() { ! CKSTACK_DAEMON_HOME="$home" timeout 30 bun "$daemon" rotate nobody >"$tmp/bad.out" 2>&1 && grep -q "usage" "$tmp/bad.out"; }
expect "rotate names its usage for a role it does not know" bad_role
empty="$tmp/empty"; mkdir -p "$empty"
no_tokens() { ! CKSTACK_DAEMON_HOME="$empty" timeout 30 bun "$daemon" rotate lead >"$tmp/none.out" 2>&1 && grep -q "start the daemon once" "$tmp/none.out"; }
expect "rotate refuses a home with no lead token, and says to start the daemon" no_tokens

# 5. A home that has only the old token file keeps that token as the lead token, and gains a worker token.
legacy="$tmp/legacy"; mkdir -p "$legacy"; echo '{"port": 0}' > "$legacy/config.json"
random_token > "$legacy/token"; restrict "$legacy/token" 600; cp "$legacy/token" "$tmp/legacy-token"
start "$legacy" "$tmp/legacy.log" || { echo "FAIL: the daemon did not start on a home with only a token file"; cat "$tmp/legacy.log"; exit 1; }
port="$(port_of "$tmp/legacy.log")"
expect "a home with only the old token file: lead-token holds that token" same_file "$legacy/lead-token" "$tmp/legacy-token"
expect "...and token still holds that token" same_file "$legacy/token" "$tmp/legacy-token"
expect "...and a worker-token is made, mode 600" mode_600 "$legacy/worker-token"
post "$(cat "$tmp/legacy-token")" store_list_notes "{\"store\":$store,\"nodeId\":\"3\"}"
expect "the old token still reads the store as the lead" ok_call "$reply"
expect "the start log of the legacy home names no token" clean "$tmp/legacy.log"

# 6. Two role files holding one value give no role: the call is refused, and is not given the lead's role.
same="$tmp/same"; mkdir -p "$same"; echo '{"port": 0}' > "$same/config.json"
start "$same" "$tmp/same.log" || { echo "FAIL: the daemon did not start on a home for the shared-token case"; cat "$tmp/same.log"; exit 1; }
port="$(port_of "$tmp/same.log")"
cp "$same/lead-token" "$same/worker-token" # the content of the worker file becomes the lead token; its mode stays 600
post "$(cat "$same/lead-token")" store_list_notes "{\"store\":$store,\"nodeId\":\"3\"}"
expect "a token that two role files share gives no role: refused with HTTP 401" [ "$S" = 401 ]

expect "the first daemon's log names no token after every rotation" clean "$tmp/d.log"
if [ "$fails" -ne 0 ]; then echo "role tokens: $fails check(s) failed"; exit 1; fi
echo "role tokens: every check passed"
