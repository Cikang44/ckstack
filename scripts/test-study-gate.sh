#!/usr/bin/env bash
# Oracle for FR-019 (APIPE-280): the study gate is the structure checker's exit code. It exits 1 on a defective
# study and 0 on a complete one, and evidence-study's Phase 1 requires the gate to pass before the study root is
# created.
set -u
here="$(cd "$(dirname "$0")/.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
store="$here/skills/store-contract/scripts/study-store.ts"
gate="$here/skills/store-contract/scripts/check-study.ts"
skill="$here/skills/evidence-study/SKILL.md"
tmp="$(tmpdir)"
trap 'rm -rf "$tmp"' EXIT

clean='{"nodes":[
 {"id":"1","identifier":"APIPE-50","title":"[STUDY] gate fixture","parent":null,"labels":[],"body":"root"},
 {"id":"2","identifier":"APIPE-51","title":"[CHARTER] gate fixture","parent":"1","labels":[],"body":"Question: may the study start?"},
 {"id":"3","identifier":"APIPE-52","title":"[LEDGER] APIPE-50 facts","parent":"1","labels":[],"body":""}],
 "documents":[
 {"id":"10","title":"gate fixture","parent":"11","text":"The map of APIPE-50."},
 {"id":"11","title":"Study index","parent":null,"text":"| Study | Root |\n|---|---|\n| gate fixture | APIPE-50 |\n"}],
 "notes":[]}'

# gate <label> <want-exit> <study-json>: seed a files store and run the gate on it.
gate_run() {
  local label="$1" want="$2" body="$3" dir="$tmp/g-$RANDOM"
  printf '%s' "$body" > "$tmp/seed.json"
  bun "$store" --seed "$dir" "$tmp/seed.json" >/dev/null || { echo "seed failed: $label"; exit 1; }
  bun "$gate" --store files --store-dir "$dir" >"$tmp/out" 2>&1
  local got=$?
  [ "$got" -eq "$want" ] || { echo "FAIL $label: gate exit $got, want $want"; cat "$tmp/out"; exit 1; }
  echo "ok   $label (gate exit $got)"
}

gate_run "a complete study opens the gate" 0 "$clean"
gate_run "a study with no index row keeps the gate shut" 1 "$(bun_eval 'const s=JSON.parse(argv[0]); s.documents[1].text="| Study | Root |\n|---|---|\n"; process.stdout.write(JSON.stringify(s))' "$clean")"

# The skill must make the gate part of Phase 1: named, run before the root is created, and a failure stops it.
phase1="$(awk '/^## Phase 1 /{f=1;next} /^## /{f=0} f' "$skill")"
[ -n "$phase1" ] || { echo "evidence-study has no Phase 1 section"; exit 1; }
printf '%s\n' "$phase1" | grep -q 'check-study.ts' || { echo "Phase 1 does not run check-study.ts"; exit 1; }
printf '%s\n' "$phase1" | grep -qi 'exit 1' || { echo "Phase 1 does not say what exit 1 does"; exit 1; }
printf '%s\n' "$phase1" | grep -qi 'refuse' || { echo "Phase 1 does not say the skill refuses to create the root"; exit 1; }
echo "ok   evidence-study Phase 1 names the gate and says what a failure does"

echo "all FR-019 checks passed"
