#!/usr/bin/env bash
# Oracles for study S2 decisions D2 to D5.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
fail=0
for g in d2 d3 d4 d5; do timeout 120 python3 -I "$here/test_dx.py" "$g" || fail=1; done
exit $fail
