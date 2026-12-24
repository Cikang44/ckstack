#!/usr/bin/env bash
# Oracle for FR-011 slice 6: each store-writing skill's boundary check fails its defect and passes its complete case.
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
store="$here/skills/store-contract/scripts/study-store.ts"
check="$here/skills/store-contract/scripts/check-boundary.ts"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
# seed <out.json> <json-of-nodes-and-notes>
# Arguments in the environment: on Windows, bun -e replaces the first argument with its [eval] path.
mkseed() { MK_PATH="$1" MK_BODY="$2" bun -e 'require("fs").writeFileSync(process.env.MK_PATH, process.env.MK_BODY)'; }
run() { # run <label> <want-exit> <skill> <seed-json-text> <item-id>
  local label="$1" want="$2" skill="$3" body="$4" item="$5" dir="$tmp/s-$RANDOM"
  mkseed "$tmp/seed.json" "$body"
  bun "$store" --seed "$dir" "$tmp/seed.json" >/dev/null || { echo "seed failed: $label"; exit 1; }
  bun "$check" --skill "$skill" --item "$item" --store files --store-dir "$dir" >"$tmp/out" 2>&1
  local got=$?
  [ "$got" -eq "$want" ] || { echo "FAIL $label: exit $got, want $want"; cat "$tmp/out"; exit 1; }
  echo "ok   $label (exit $got)"
}
ck='{"nodes":[{"id":"1","title":"[FR-011] thing","parent":null,"labels":[],"body":""}],"notes":[NOTES],"documents":[]}'
run "ck-ship: an item with its oracle result and a merge" 0 ck-ship "${ck/NOTES/'{"nodeId":"1","id":"1-1","body":"Oracle: pass (test-store-move.sh)","replyTo":null},{"nodeId":"1","id":"1-2","body":"Done: merged as bee814b","replyTo":null},{"nodeId":"1","id":"1-3","body":"Merged: bee814b","replyTo":null}'}" 1
run "ck-ship: Done with no merge recorded is a defect" 1 ck-ship "${ck/NOTES/'{"nodeId":"1","id":"1-1","body":"Oracle: pass","replyTo":null},{"nodeId":"1","id":"1-2","body":"Done: merged","replyTo":null}'}" 1
run "ck-ship: no oracle result is a defect" 1 ck-ship "${ck/NOTES/'{"nodeId":"1","id":"1-1","body":"started","replyTo":null}'}" 1
tv='{"nodes":[{"id":"1","title":"[T-3] parse dates","parent":null,"labels":[],"body":""}],"notes":[NOTES],"documents":[]}'
run "tasks-to-mvp: verification and review both stored" 0 tasks-to-mvp "${tv/NOTES/'{"nodeId":"1","id":"1-1","body":"Verification: oracle passed","replyTo":null},{"nodeId":"1","id":"1-2","body":"Review: isolated reviewer, no findings","replyTo":null}'}" 1
run "tasks-to-mvp: no review stored is a defect" 1 tasks-to-mvp "${tv/NOTES/'{"nodeId":"1","id":"1-1","body":"Verification: oracle passed","replyTo":null}'}" 1
ev='{"nodes":[{"id":"1","title":"[EVOLVE] review-code — cycle 1","parent":null,"labels":["evolve","evolve:review-code"],"body":""},{"id":"2","title":"SE1.1 — baseline 14 of 30","parent":"1","labels":["evolve-fact","evolve:review-code"],"body":""}],"notes":[NOTES],"documents":[]}'
run "skill-evolution: a cycle with fact items and a result" 0 skill-evolution "${ev/NOTES/'{"nodeId":"1","id":"1-1","body":"Result: rejected; facts do not support the edit","replyTo":null}'}" 1
nofact='{"nodes":[{"id":"1","title":"[EVOLVE] review-code — cycle 1","parent":null,"labels":["evolve","evolve:review-code"],"body":""}],"notes":[NOTES],"documents":[]}'
run "skill-evolution: a cycle with no fact items is a defect" 1 skill-evolution "${nofact/NOTES/'{"nodeId":"1","id":"1-1","body":"Result: rejected","replyTo":null}'}" 1
echo "store boundary checks: every defect is caught and every complete case passes"
