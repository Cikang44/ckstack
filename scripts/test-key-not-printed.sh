#!/usr/bin/env bash
# Oracle for FR-011 (APIPE-312): the itsaplan API key's contents never reach standard output or standard error.
# A random sentinel stands in for the key, in a temporary key file only. The checker runs against an unreachable
# store, so it fails on the network, which is the path where an error message is most likely to echo the key.
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
check="$here/skills/store-contract/scripts/check-study.js"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL $1"; exit 1; }

# The sentinel: random, unmistakable, and not a real key. It is written to a temporary key file and nowhere else.
sentinel="SENTINEL-KEY-$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
keyfile="$tmp/key"
printf '%s\n' "$sentinel" > "$keyfile"
chmod 600 "$keyfile"

# Positive control: the detector finds the sentinel when it is printed, so a clean run below means something.
bun -e 'console.error(require("fs").readFileSync(process.argv[1], "utf8"))' "$keyfile" 2>"$tmp/control" || fail "the control could not print the key file"
grep -qF -- "$sentinel" "$tmp/control" || fail "the detector does not find the sentinel when it is printed"

# The unreachable store: a high loopback port with nothing listening, so every request is refused at once.
# (Low ports such as 9 are refused by fetch before any connection is made, which would not exercise the network path.)
timeout 60 bun "$check" --store itsaplan --project SENTINELPROJECT --base http://127.0.0.1:59993 --key-file "$keyfile" \
  >"$tmp/out" 2>"$tmp/err"
got=$?
[ "$got" -ne 124 ] || fail "the checker did not finish within 60 s"

# The run must reach the network, or a clean output proves nothing: the store opened, and a request was refused.
grep -qF -- "store: itsaplan" "$tmp/err" || fail "the checker did not open the itsaplan store (exit $got)"
grep -qE -- "fetch failed|ECONNREFUSED" "$tmp/err" || fail "the checker made no refused request to the unreachable store (exit $got)"

# Redacted copies for any failure message: the sentinel never appears in this script's own output.
redacted() { sed "s/$sentinel/<SENTINEL>/g" "$1"; }

grep -qF -- "$sentinel" "$tmp/out" && { echo "FAIL the key reached standard output:"; redacted "$tmp/out"; exit 1; }
grep -qF -- "$sentinel" "$tmp/err" && { echo "FAIL the key reached standard error:"; redacted "$tmp/err"; exit 1; }

echo "ok   the key reaches neither standard output nor standard error (checker exit $got, unreachable store)"
echo "all FR-011 checks passed"
