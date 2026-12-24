#!/usr/bin/env bash
# Oracle for FR-011 slice 2: a file store with no folder named goes to .ckstack/ at the git root, or at the working directory without one.
set -u
here="$(cd "$(dirname "$0")/.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
store="$here/skills/store-contract/scripts/study-store.ts"
tmp="$(tmpdir)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/proj/sub" && git -C "$tmp/proj" init -q
got="$(cd "$tmp/proj/sub" && bun --input-type=module -e "import('$store').then((m) => console.log(m.defaultStoreDir()))")"
# The folder is .ckstack inside the given directory. The store prints a Windows path (backslashes, long names),
# so compare the parent by identity (-ef), not by string.
inside() { # inside <printed path> <directory>
  local p; p="$(cygpath -u "$1" 2>/dev/null || printf '%s' "$1")"
  [ "$(basename "$p")" = ".ckstack" ] && [ "$(dirname "$p")" -ef "$2" ]
}
inside "$got" "$tmp/proj" || { echo "in a git project: got '$got', want .ckstack in $tmp/proj"; exit 1; }
mkdir -p "$tmp/plain"
got="$(cd "$tmp/plain" && bun --input-type=module -e "import('$store').then((m) => console.log(m.defaultStoreDir()))")"
inside "$got" "$tmp/plain" || { echo "outside git: got '$got', want .ckstack in $tmp/plain"; exit 1; }
echo "default folder: .ckstack at the git root, or in the working directory outside git"
