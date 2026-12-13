#!/usr/bin/env bash
# Oracle for FR-005 and FR-006 (S-005, DEC-006): the standing check for retired paths and the store-contract layout.
# It replaces four one-time checks, deleted in the same change: test-solution-docs.sh, test-store-details-moved.sh,
# test-store-home.sh and test-store-move.sh. Each absence and layout assertion they made is a case below. The store-move
# link check and the store self-test call (run under bun, not node) are folded in.
# Prints one "ok <case>" line per passing case; scripts/run-all-tests.sh and scripts/test-oracle-count.sh count those lines.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
s="skills/store-contract"
fails=0

ok()  { echo "ok $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
present() { if [ -f "$root/$1" ]; then ok "present $1"; else bad "missing $1"; fi; }
absent()  { if [ ! -e "$root/$1" ]; then ok "absent $1"; else bad "$1 is still in the tree"; fi; }

# 1. Retired paths are gone.
absent skills/evidence-study/references/store-details.md   # test-store-details-moved.sh
absent $s/references/itsaplan-adapter.md                    # test-solution-docs.sh
absent skills/evidence-study/scripts/study-store.js         # test-store-home.sh
absent skills/evidence-study/scripts/store-mcp.js           # test-store-home.sh

# 2. Nothing points at the retired store-details file. Known references that this change does not edit are listed by
#    name and accepted; any other reference fails. They are history (the baseline record and the spec file lists), plus one
#    inert exclusion entry in test-runtime.sh that names the deleted test-store-details-moved.sh. Clear them in a later change.
known_store_details_refs="scripts/oracle-baseline.txt scripts/test-runtime.sh specs/code-structure/plan.md specs/code-structure/tasks.md"
store_details_refs="$(git -C "$root" grep -l -F store-details -- . ':!scripts/test-retired-paths.sh' 2>/dev/null || true)"
unknown_refs=""
for f in $store_details_refs; do
  case " $known_store_details_refs " in *" $f "*) ;; *) unknown_refs="$unknown_refs $f" ;; esac
done
if [ -z "$unknown_refs" ]; then ok "nothing points at store-details beyond the known references"
else bad "something still points at store-details:$unknown_refs"; fi
echo "note: known store-details references not edited by this check: $known_store_details_refs"

# 3. The store-contract layout: one README per solution, the contract files, and the store implementation and MCP server.
present $s/itsaplan/README.md
present $s/files/README.md
present $s/SKILL.md
present $s/references/store-contract.md
present $s/references/store-rules.md
present $s/scripts/study-store.js
present $s/scripts/store-mcp.js
if grep -q 'itsaplan/' "$root/$s/SKILL.md" && grep -q 'files/' "$root/$s/SKILL.md"; then
  ok "store-contract SKILL.md names both solution folders"
else bad "store-contract SKILL.md does not name both solution folders"; fi
if grep -q 'nodes\.json\|documents/\*\.json\|notes/<id>\.jsonl' "$root/$s/references/store-contract.md"; then
  bad "the contract still describes the retired layout"
else ok "the contract does not describe the retired layout"; fi
if grep -q 'nodes/<id>\.md' "$root/$s/references/store-contract.md"; then
  ok "the contract shows the current files layout"
else bad "the contract does not show the current files layout"; fi
for f in validate-run.js post-facts.js check-review.js; do
  if grep -q 'store-contract/scripts/study-store.js' "$root/skills/evidence-study/scripts/$f" 2>/dev/null; then
    ok "evidence-study/scripts/$f imports the shared store"
  else bad "evidence-study/scripts/$f does not import the shared store"; fi
done

# 4. The moved store passes its self-test under bun.
if bun "$root/$s/scripts/study-store.js" --self-test >/dev/null 2>&1; then ok "store self-test passes under bun"
else bad "the store fails its self-test under bun"; fi

# 5. Every link into the store-contract skill resolves (the store-move link check, with the shared rules oracle).
links_out="$(python3 -I - "$root" 2>&1 <<'PY'
import os, re, sys, glob
root = sys.argv[1]
bad = []
links = 0
for md in glob.glob(os.path.join(root, "skills", "*", "**", "*.md"), recursive=True):
    text = open(md, encoding="utf-8").read()
    for target in re.findall(r"\]\(([^)]*store-(?:contract|rules)[^)]*)\)", text) + re.findall(r"`((?:\.\./)*[^`\s/]*/[^`\s]*store-(?:contract|rules)\.md)`", text):
        if target.startswith("http"):
            continue
        links += 1
        path = target.split("#", 1)[0]  # the anchor is not a file
        if not os.path.exists(os.path.normpath(os.path.join(os.path.dirname(md), path))):
            bad.append(f"{os.path.relpath(md, root)} -> {target}")
if bad:
    print("unresolved links:\n  " + "\n  ".join(bad))
    sys.exit(1)
print(links)
PY
)"
links_rc=$?
if [ "$links_rc" -eq 0 ]; then ok "links into the store-contract skill resolve: $links_out"
else bad "links into the store-contract skill do not resolve: $links_out"; fi
if bash "$root/scripts/test-store-rules.sh" >/dev/null 2>&1; then ok "store rules oracle passes"
else bad "store rules oracle failed"; fi

if [ "$fails" -gt 0 ]; then
  echo "retired-paths: $fails case(s) failed"
  exit 1
fi
echo "retired-paths: all cases pass; this one check replaces the four one-time checks"
exit 0
