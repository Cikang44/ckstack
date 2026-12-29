#!/usr/bin/env bash
# Oracle: the delivery gates fail closed. A gate that cannot read the repository fails, an oracle that
# cannot run is not a failing test, and a rename or a space in a name cannot slip past the scope gate.
set -u
S="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
fails=0
want() { # want <name> <exit code> <command...>
  local name="$1" code="$2" got; shift 2
  "$@" >"$work/out" 2>&1; got=$?
  if [ "$got" = "$code" ]; then echo "ok   $name"; else echo "FAIL $name (exit $got, want $code): $(head -c 300 "$work/out")"; fails=$((fails + 1)); fi
}
r="$work/repo"; mkdir -p "$r/sub" "$work/plain"
g() { git -C "$r" -c user.name=t -c user.email=t@example.invalid -c core.autocrlf=false "$@"; }
g init -q -b master
printf 'one\ntwo\nthree\n' > "$r/a.txt"; printf 'keep\n' > "$r/old.txt"
g add -A; g commit -q -m base; base="$(g rev-parse HEAD)"
sl() { python3 -I "$S/sliceloop.py" "$@"; }

want "gates: an unknown base fails" 1 sl gates --no-freeze fail-closed --tier 1 --repo "$r" --base nosuchref --declare a.txt --oracle true
want "gates: a folder that is not a repository fails" 1 sl gates --no-freeze fail-closed --tier 1 --repo "$work/plain" --base HEAD --declare a.txt --oracle true

printf 'x\n' > "$r/my file.txt"
want "gates: a declared name with a space passes" 0 sl gates --no-freeze fail-closed --tier 1 --repo "$r" --base "$base" --declare "my file.txt" --oracle true
rm "$r/my file.txt"

printf 'x\n' > "$r/outside.txt"
want "gates: an undeclared file is seen from a subfolder" 1 sl gates --no-freeze fail-closed --tier 1 --repo "$r/sub" --base "$base" --declare a.txt --oracle true
rm "$r/outside.txt"

g mv old.txt new.txt; g commit -q -m rename
want "gates: renaming an undeclared file fails scope" 1 sl gates --no-freeze fail-closed --tier 1 --repo "$r" --base "$base" --declare new.txt --oracle true
want "gates: a declared rename passes" 0 sl gates --no-freeze fail-closed --tier 1 --repo "$r" --base "$base" --declare new.txt,old.txt --oracle true

want "red: a command that does not exist is not a failing test" 2 sl red --repo "$r" --oracle "no-such-command-xyz"
want "red: a missing script is not a failing test" 2 sl red --repo "$r" --oracle "bash scripts/typo.sh"
want "red: a missing Python file is not a failing test" 2 sl red --repo "$r" --oracle "python3 -I tests/typo.py"
printf 'exit 127\n' > "$r/notfound.sh"
want "red: exit 127 is not a failing test" 2 sl red --repo "$r" --oracle "bash notfound.sh"
printf 'exit 1\n' > "$r/fails.sh"
want "red: a script that runs and fails is ready" 0 sl red --repo "$r" --oracle "bash fails.sh"
want "red: a passing oracle is still not ready" 1 sl red --repo "$r" --oracle true

[ "$fails" = 0 ] && { echo "test-fail-closed: all checks passed"; exit 0; }
echo "test-fail-closed: $fails FAILED"; exit 1
