#!/usr/bin/env bash
# Oracle for FR-011 slice 2: a file store with no folder named goes to .ckstack/ at the git root, or at the working directory without one.
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
store="$here/skills/evidence-study/scripts/study-store.js"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/proj/sub" && git -C "$tmp/proj" init -q
got="$(cd "$tmp/proj/sub" && node --input-type=module -e "import('$store').then((m) => console.log(m.defaultStoreDir()))")"
[ "$got" = "$tmp/proj/.ckstack" ] || { echo "in a git project: got '$got', want $tmp/proj/.ckstack"; exit 1; }
mkdir -p "$tmp/plain"
got="$(cd "$tmp/plain" && node --input-type=module -e "import('$store').then((m) => console.log(m.defaultStoreDir()))")"
[ "$got" = "$tmp/plain/.ckstack" ] || { echo "outside git: got '$got', want $tmp/plain/.ckstack"; exit 1; }
echo "default folder: .ckstack at the git root, or in the working directory outside git"
