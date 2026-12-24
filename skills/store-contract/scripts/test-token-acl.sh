#!/usr/bin/env bash
# On Windows a token file must be readable only by its owner, SYSTEM and Administrators (store-daemon.ts readAclBreach).
# A daemon start is refused when a token file grants anyone else access, and it starts again once that access is removed.
# The token value never reaches the log. Runs on Windows only; test-role-tokens.sh covers the mode-600 rule elsewhere.
set -u
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) ;; *) echo "skip: the ACL rule applies on Windows only"; exit 0 ;; esac

here="$(cd "$(dirname "$0")/../../.." && pwd)"
daemon="$here/skills/store-contract/scripts/store-daemon.ts"
tmp="$(mktemp -d)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT
home="$tmp/home"; mkdir -p "$home"
homew="$(cygpath -m "$home")"
fails=0
expect() { if "${@:2}"; then echo "ok:   $1"; else echo "FAIL: $1"; fails=$((fails + 1)); fi; }

# start_once <log>: starts the daemon on $homew. Prints "up" once it listens (then stops it), "refused" if it exits.
start_once() {
  CKSTACK_DAEMON_HOME="$homew" bun "$daemon" >"$1" 2>&1 &
  local pid=$! i
  for i in $(seq 120); do
    if grep -q "listening on" "$1"; then kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; echo up; return 0; fi
    if ! kill -0 "$pid" 2>/dev/null; then wait "$pid"; echo refused; return 0; fi
    sleep 0.25
  done
  kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; echo timeout
}
grant_everyone() { MSYS_NO_PATHCONV=1 icacls.exe "$(cygpath -w "$1")" /grant "*S-1-1-0:R" >/dev/null; }
revoke_everyone() { MSYS_NO_PATHCONV=1 icacls.exe "$(cygpath -w "$1")" /remove "*S-1-1-0" >/dev/null; }

# 1. A first start makes the token files, private to the owner, and listens.
state="$(start_once "$tmp/first.log")"
if [ "$state" = up ]; then echo "ok:   a first start makes the tokens and listens"; else echo "FAIL: first start was $state"; cat "$tmp/first.log"; fails=$((fails + 1)); fi

lead="$home/lead-token"
[ -f "$lead" ] || { echo "FAIL: no lead-token written"; fails=$((fails + 1)); }

# 2. Private files: a second start listens (positive control).
state="$(start_once "$tmp/second.log")"
if [ "$state" = up ]; then echo "ok:   private token files start the daemon"; else echo "FAIL: private files refused ($state)"; cat "$tmp/second.log"; fails=$((fails + 1)); fi

# 3. Everyone can read the lead token: the start is refused, and the reason names the rule, not the token.
grant_everyone "$lead"
state="$(start_once "$tmp/leak.log")"
if [ "$state" = refused ]; then echo "ok:   a token readable by Everyone refuses the start"; else echo "FAIL: start with an open token was $state"; fails=$((fails + 1)); fi
if grep -q "readable only by its owner" "$tmp/leak.log" && grep -q "Everyone" "$tmp/leak.log"; then
  echo "ok:   the refusal names the rule and the principal"
else
  echo "FAIL: refusal message missing the rule or principal"; cat "$tmp/leak.log"; fails=$((fails + 1))
fi
token="$(cat "$lead")"
if grep -qF -- "$token" "$tmp/leak.log"; then echo "FAIL: the token value reached the log"; fails=$((fails + 1)); else echo "ok:   the token value reaches no log"; fi

# 4. Access removed: the start listens again.
revoke_everyone "$lead"
state="$(start_once "$tmp/fixed.log")"
if [ "$state" = up ]; then echo "ok:   removing the grant lets the daemon start again"; else echo "FAIL: start after fixing ACL was $state"; cat "$tmp/fixed.log"; fails=$((fails + 1)); fi

if [ "$fails" = 0 ]; then echo "test-token-acl: all checks passed"; else echo "test-token-acl: $fails FAILED"; fi
exit $((fails > 0))
