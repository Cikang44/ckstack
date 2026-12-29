#!/usr/bin/env bash
# Oracle for the delivery-core skill entry point: SKILL.md exists, names real scripts, and every command it documents runs.
# Exits 0 only if every check holds.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
skill="$here/.."
repo="$(cd "$skill/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failures=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }
md="$skill/SKILL.md"
S="skills/delivery-core/scripts"

[ -f "$md" ] && pass "SKILL.md exists" || { fail "SKILL.md is missing"; echo "wiring: 1 check(s) failed"; exit 1; }
grep -q '^name: delivery-core$' "$md" && pass "frontmatter names delivery-core" || fail "frontmatter does not name delivery-core"
grep -q '^description: ' "$md" && pass "frontmatter has a description" || fail "frontmatter has no description"

# Every script path the document names exists.
for p in $(grep -oE '<skills>/delivery-core/scripts/[A-Za-z0-9_.-]+' "$md" | sed 's|^<skills>/|skills/|' | sort -u); do
  [ -f "$repo/$p" ] && pass "documented script exists: $p" || fail "documented script does not exist: $p"
done

# Every status the driver can print is documented, and so is every subcommand.
for s in ask stop needs-human handoff pending-invoke no-progress max-steps; do
  grep -q "^| \`$s\` |" "$md" && pass "status documented: $s" || fail "status not documented: $s"
done
for c in "intake.py classify" "intake.py frame" "drive.py --tier" "sliceloop.py red" "sliceloop.py gates" "sliceloop.py attempt" "sliceloop.py merge" "sliceloop.py stop" "sliceloop.py report"; do
  grep -q "$c" "$md" && pass "command documented: $c" || fail "command not documented: $c"
done

cd "$repo"
# The commands run.
out="$(python3 -I $S/intake.py classify --kind task "Fix the plan coverage bug" 2>/dev/null)"
printf '%s' "$out" | python3 -c 'import json,sys; assert json.load(sys.stdin)["kind"]=="task"' 2>/dev/null && pass "intake classify runs" || fail "intake classify did not run: $out"

cat > "$work/frame.md" <<'FRAME'
- **Requirement id:** FR-103
- **Problem:** p
- **Non-goals:** not the default branch
- **Success measure:** the test passes
- **Blast radius:** tier 1, scripts only
- **Tier confirmed by:** owner
FRAME
python3 -I $S/intake.py frame "$work/frame.md" >/dev/null 2>&1 && pass "intake frame accepts a complete frame" || fail "intake frame rejected a complete frame"
sed -i '/Problem/d' "$work/frame.md"
python3 -I $S/intake.py frame "$work/frame.md" >/dev/null 2>&1; [ $? -eq 1 ] && pass "intake frame rejects an incomplete frame with exit 1" || fail "intake frame did not exit 1 on an incomplete frame"

mkdir "$work/feature"
out="$(python3 -I $S/drive.py --tier 3 "$work/feature" 2>/dev/null)"
printf '%s' "$out" | python3 -c 'import json,sys; assert json.load(sys.stdin)["status"]=="pending-invoke"' 2>/dev/null && pass "drive runs as a dry run" || fail "drive did not run: $out"

# A throwaway repository for the slice commands.
r="$work/repo"; mkdir "$r"
g() { git -C "$r" -c user.name=t -c user.email=t@example.invalid "$@"; }
g init -q -b master; echo one > "$r/a.txt"; g add -A; g commit -q -m base
base="$(g rev-parse HEAD)"
python3 -I $S/sliceloop.py red --repo "$r" --oracle "test -f missing.txt" >/dev/null 2>&1 && pass "red: an oracle that fails now is ready" || fail "red rejected an oracle that fails"
python3 -I $S/sliceloop.py red --repo "$r" --oracle "true" >/dev/null 2>&1; [ $? -eq 1 ] && pass "red: an oracle that already passes is not ready (exit 1)" || fail "red accepted an oracle that already passes"
echo two >> "$r/a.txt"
python3 -I $S/sliceloop.py gates --no-freeze wiring --tier 1 --repo "$r" --base "$base" --declare a.txt --oracle "true" >/dev/null 2>&1 && pass "gates pass for a declared change" || fail "gates failed a clean change"
echo x > "$r/stray.txt"
python3 -I $S/sliceloop.py gates --no-freeze wiring --tier 1 --repo "$r" --base "$base" --declare a.txt --oracle "true" >/dev/null 2>&1; [ $? -eq 1 ] && pass "gates fail an undeclared file (exit 1)" || fail "gates passed an undeclared file"
rm "$r/stray.txt"

st="$work/attempts.json"
for i in 1 2; do python3 -I $S/sliceloop.py attempt --state "$st" --failure "red $i" >/dev/null 2>&1; done
out="$(python3 -I $S/sliceloop.py attempt --state "$st" --failure "red 3" 2>/dev/null)"; rc=$?
printf '%s' "$out" | python3 -c 'import json,sys; r=json.load(sys.stdin); assert r["attempts"]==3 and r["escalate"] is True' 2>/dev/null && [ $rc -eq 1 ] && pass "the third failed attempt escalates (exit 1)" || fail "attempt counter wrong: rc=$rc $out"
out="$(python3 -I $S/sliceloop.py attempt --state "$st" --failure "red 4" 2>/dev/null)"
printf '%s' "$out" | python3 -c 'import json,sys; r=json.load(sys.stdin); assert r["attempts"]==3 and r["escalate"] is True' 2>/dev/null && pass "a spent budget stays spent: no fourth attempt is counted" || fail "a fourth attempt was counted: $out"
echo '{bad' > "$work/bad.json"
python3 -I $S/sliceloop.py attempt --state "$work/bad.json" --failure x >/dev/null 2>&1; [ $? -eq 2 ] && pass "an unreadable counter file is an error, not a reset budget" || fail "an unreadable counter reset the budget"

echo '[1]' > "$work/shape.json"
python3 -I $S/sliceloop.py attempt --state "$work/shape.json" --failure x >/dev/null 2>&1; [ $? -eq 2 ] && pass "a counter file of the wrong shape is an error, not a reset budget" || fail "a counter file of the wrong shape reset the budget"

g checkout -q -b feature; echo f > "$r/f.txt"; g add -A; g commit -q -m f; g checkout -q master; g branch ck-integration
python3 -I $S/sliceloop.py merge --repo "$r" --branch feature --into master >/dev/null 2>&1; [ $? -eq 2 ] && pass "merge into the default branch is refused (exit 2)" || fail "merge into the default branch was not refused"
python3 -I $S/sliceloop.py merge --repo "$r" --branch feature --into ck-integration >/dev/null 2>&1 && pass "merge into the integration branch succeeds" || fail "merge into the integration branch failed"

# The skill names no study skill as something to run.
if grep -iE '(invoke|load|run|follow|start|use|call)' "$md" | grep -iE 'evidence-study|study-review|study-synthesis' | grep -ivE 'never|not |must not|do not' >/dev/null 2>&1; then
  fail "SKILL.md tells the reader to run a study skill"
else
  pass "SKILL.md never tells the reader to run a study skill"
fi
grep -q '\.\./ck-ship/SKILL.md' "$md" && pass "the rules are ck-ship's" || fail "the skill does not point at ck-ship for its rules"

echo
if [ "$failures" -eq 0 ]; then echo "wiring: all checks passed"; exit 0; fi
echo "wiring: $failures check(s) failed"; exit 1
