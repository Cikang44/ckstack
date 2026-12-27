#!/usr/bin/env bash
# Oracle for S2 of the delivery-core plan. Exits 0 only if every check holds.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
exec timeout 120 python3 -I "$here/test_intake.py"
