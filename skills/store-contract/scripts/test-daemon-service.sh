#!/usr/bin/env bash
# FR-112 (S-014, T-015): the store daemon runs as a systemd user service, so it starts with the owner's session and restarts
# after a failure. This checks the unit file (Restart=on-failure, RestartSec=2, WantedBy=default.target, and an ExecStart that
# runs store-daemon.ts with bun, with no path to this machine), verifies a copy of it with the placeholder paths replaced
# (skipped when systemd-analyze is missing), and checks that a call through the shim with no daemon running fails and its
# message names the daemon home and the start command. It installs nothing and calls no systemctl.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd -P)"
. "$here/scripts/lib/testenv.sh"
scripts="$here/skills/store-contract/scripts"
unit="$scripts/store-daemon.service"
daemon="$scripts/store-daemon.ts"
shim="$scripts/store-mcp.ts"
tmp="$(tmpdir)"
trap 'rm -rf "$tmp"' EXIT
fails=0
expect() { if "${@:2}"; then echo "ok:   $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }
unit_has() { grep -qxF -- "$1" "$unit" 2>/dev/null; }
unit_matches() { grep -qE -- "$1" "$unit" 2>/dev/null; }
no_machine_path() { test -f "$unit" && ! grep -qF -- "$here" "$unit" && ! grep -qF -- "${HOME:-/nonexistent}/" "$unit"; }

echo "== unit file: $unit"
expect "the unit file exists" test -f "$unit"
expect "Restart=on-failure" unit_has "Restart=on-failure"
expect "RestartSec=2" unit_has "RestartSec=2"
expect "WantedBy=default.target" unit_has "WantedBy=default.target"
expect "ExecStart runs store-daemon.ts with bun" unit_matches '^ExecStart=.*bun .*store-daemon\.ts$'
expect "the ExecStart placeholder is explained in a comment" unit_matches '^#.*placeholder'
expect "no absolute path to this machine is hardcoded" no_machine_path

echo "== systemd-analyze verify"
if command -v systemd-analyze >/dev/null 2>&1; then
  copy="$tmp/store-daemon.service"
  sed -e "s|/PATH/TO/bun|$(command -v bun)|" -e "s|/PATH/TO/ckstack/skills/store-contract/scripts/store-daemon.ts|$daemon|" "$unit" > "$copy" 2>/dev/null
  expect "systemd-analyze verify accepts the unit with the repo's paths" systemd-analyze verify "$copy"
else
  echo "skip: systemd-analyze is not installed, so the unit file was not verified"
fi

echo "== shim with no daemon running"
home="$tmp/home"; mkdir -p "$home"
request='{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"store_list_nodes","arguments":{"store":{"kind":"files","dir":"'"$tmp/store"'"}}}}'
# The shim prints the command as a Windows user would type it (backslashes on Windows), inside a JSON string, so each
# backslash is escaped in the reply.
daemon_as_shown="$daemon"; is_windows && daemon_as_shown="$(cygpath -w "$daemon" | sed 's/\\/\\\\/g')"
shim_refuses() {
  printf '%s\n' "$request" | CKSTACK_DAEMON_HOME="$home" timeout 60 bun "$shim" > "$tmp/shim.out" 2>"$tmp/shim.err"
  grep -qF '"error"' "$tmp/shim.out" && ! grep -qF '"result"' "$tmp/shim.out" \
    && grep -qF "Its home is $home; start it with: CKSTACK_DAEMON_HOME=$home bun $daemon_as_shown" "$tmp/shim.out"
}
expect "a call through the shim fails, and its message names the daemon home and the start command" shim_refuses

echo
if [ "$fails" -ne 0 ]; then
  echo "daemon service: $fails check(s) failed"
  exit 1
fi
echo "daemon service: all checks passed"
exit 0
