#!/usr/bin/env bash
# Skills run in other projects, so no skill document may call a script by a path relative to this repository.
set -u
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2
hits="$(grep -rnE '(python3|bun|bash|node)( -I)? +"?skills/' --include='*.md' skills)"
if [ -n "$hits" ]; then
  printf '%s\n' "$hits" | cut -c1-160
  echo "test-skill-paths: FAILED ($(printf '%s\n' "$hits" | wc -l) commands only work inside ckstack)"
  exit 1
fi
# Every document that uses the <skills> placeholder says what it stands for.
fails=0
for f in $(grep -rlF '<skills>/' --include='*.md' skills); do
  grep -qF '`<skills>` is' "$f" || { echo "FAIL $f uses <skills> without defining it"; fails=$((fails + 1)); }
done
# Every script a command names exists.
for rel in $(grep -rhoE '<skills>/[A-Za-z0-9_./-]+\.(py|ts|js|sh)' --include='*.md' skills | sed 's|^<skills>/||' | sort -u); do
  [ -f "skills/$rel" ] || { echo "FAIL skills/$rel is named by a skill and does not exist"; fails=$((fails + 1)); }
done
[ "$fails" = 0 ] && { echo "test-skill-paths: all checks passed"; exit 0; }
exit 1
