#!/usr/bin/env bash
# T-008 oracle: the five docs that describe where facts live say what the code does. A fact is a child item of the
# [LEDGER] item, written by fact-items.js (FR-120 to FR-126, FR-134); the legacy comment form is described as legacy.
# DEC-001 in the spec names the Cites links (FR-121), so its decided line no longer says "what it affects".
# It fails while a stale statement remains, and passes once the stale statements are gone and the item-form statements
# are present. The grep checks are a floor: the text itself must also be read in full. Exit 0 green, 1 red.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
root="$here/../../.."
skill="$here/../SKILL.md"
runbook="$here/../references/runbook.md"
readme="$here/../../store-contract/itsaplan/README.md"
contract="$here/../../store-contract/references/store-contract.md"
review="$here/../../study-review/SKILL.md"
spec="$root/specs/evidence-facts-items/spec.md"

failures=0
ok()  { echo "ok    $1"; }
bad() { echo "FAIL  $1"; failures=$((failures + 1)); }

for f in "$skill" "$runbook" "$readme" "$contract" "$review" "$spec"; do
  if [ ! -f "$f" ]; then
    echo "FAIL  file missing: $f"
    exit 1
  fi
done

# A stale statement: the fixed string must not appear in the file (case-sensitive, so the exact form is matched).
absent() { # file, label, fixed string
  if grep -Fq -- "$3" "$1"; then bad "$2 (stale text still present: \"$3\")"; else ok "$2"; fi
}
# A new statement: the fixed string must appear in the file.
has() { # file, label, fixed string
  if grep -Fq -- "$3" "$1"; then ok "$2"; else bad "$2 (missing: \"$3\")"; fi
}
# A new statement: an extended regex must match some line (case-insensitive).
matches() { # file, label, ERE
  if grep -Eiq -- "$3" "$1"; then ok "$2"; else bad "$2 (no line matches /$3/)"; fi
}

echo "== stale statements in evidence-study/SKILL.md"
absent "$skill" "no 'facts are append-only notes' (store section)"         "facts are append-only notes"
absent "$skill" "no 'not nodes' contrast (store section)"                  "not nodes"
absent "$skill" "no 'one node per fact' board rule (store section)"       "One node per fact"
absent "$skill" "no grade axes as labels on [LEDGER] (store section)"      "Grade axes are labels applied once to"
absent "$skill" "no 'get a volatile label' on facts (volatile section)"   'get a `volatile` label'
absent "$skill" "no 'Legacy form (the default)' (where a fact lives)"      "Legacy form (the default)"
absent "$skill" "no 'that means a new comment and a reply' rule (Rule 1)" "that means a **new comment** on B"

echo "== stale statements in evidence-study/references/runbook.md"
absent "$runbook" "no 'One comment per fact.' ledger description (§2)"    "One comment per fact."
absent "$runbook" "no 'Fact comment shape' heading (§3)"                  "**Fact comment shape**"
absent "$runbook" "no 'facts are comments on' decision note (§4)"          "facts are comments on"
absent "$runbook" "no 'reason the legacy form keeps facts as' rationale (§7)" "This is the reason the legacy form keeps facts as"
absent "$runbook" "no legacy-only post-facts command without a store (§3)" '--issue "$LEDGER" --pace 500'

echo "== stale statements in store-contract/itsaplan/README.md"
absent "$readme" "no 'every fact as an append-only comment' (object map)"  "every fact as an append-only comment on"
absent "$readme" "no 'This is why facts are comments.' (why-shape)"        "This is why facts are comments."
absent "$readme" "no 'no parent filter' (the list is not filterable)"      "no parent filter"
absent "$readme" "no 'Default: comments.' (where files and findings go)"   "Default: comments."
absent "$readme" "no post-facts.js 'as a note' description (helper table)" "append each fact as a note through the store contract"
absent "$readme" "no 'exists as a ledger comment**' (validator check)"      "exists as a ledger comment**"

echo "== stale statements in store-contract/references/store-contract.md"
absent "$contract" "no fact concept as a note on [LEDGER] (§1)"            "| **Fact** | A note on the \`[LEDGER]\` node"
absent "$contract" "no 'the only write a fact needs' (§2)"                 "the only write a fact needs"
absent "$contract" "no 'a correction is a new note' as the only rule (§1)" "A correction is a new note plus a reply on the note it corrects. Nothing"
absent "$contract" "no 'comments on the ledger and on decisions' (§1)"    "comments on the ledger and on decisions"

echo "== stale statements in study-review/SKILL.md"
absent "$review" "no 'open the actual comment' check instruction (Phase 1)" "comment, not the report's paraphrase"
absent "$review" "no 'cites no ledger comment' map check (Phase 1)"         "cites no ledger comment"
absent "$review" "no 'resolves to a comment on [LEDGER]' map check (Phase 1)" "resolves to a comment on \`[LEDGER]\`"

echo "== new statements: a fact is a child item of the ledger, as built"
matches "$skill" "SKILL: the item form is a child item of [LEDGER]"     "child item"
has      "$skill" "SKILL: the item form names the child item of [LEDGER]" 'a child item of `[LEDGER]`'
has      "$skill" "SKILL: what the item body holds is stated"           "What the item body holds"
has      "$skill" "SKILL: Provenance and Support are not written as fields" "are not written as fields"
has      "$skill" "SKILL: supersession of an item-held fact is not built" "Supersession of an item-held fact is not built"
has      "$skill" "SKILL: a changed claim under an existing ID is refused" "a changed claim under an existing ID is refused"
matches  "$skill" "SKILL: volatile on items is not built"               "volatile.*not built|not built.*volatile"
matches  "$skill" "SKILL: the cost of the item form is stated"          "nothing excludes children"
matches  "$skill" "SKILL: each Cites key gets one relates link"         "Cites.*relates|relates.*Cites"
matches  "$skill" "SKILL: the legacy comment form is named as legacy"   "legacy.*comment|comment.*legacy"
matches  "$skill" "SKILL: the writer's flag is named"                   "as-items"

echo "== new statements: runbook"
has      "$runbook" "runbook: legacy fact comment shape is named as legacy" "Legacy form: fact comment shape"
has      "$runbook" "runbook: the decision note says facts are child items" "facts are child items of **[LEDGER] Facts**"
matches  "$runbook" "runbook: the item form is a child item of [LEDGER]" "child item.*\[LEDGER\]|\[LEDGER\].*child item"
matches  "$runbook" "runbook: each Cites key gets one relates link"     "Cites.*relates|relates.*Cites"
matches  "$runbook" "runbook: the item body carries Cites"              "Cites:"
matches  "$runbook" "runbook: the flag --as-items is named"             "as-items"

echo "== new statements: store-contract/itsaplan/README.md"
has      "$readme" "README: post-facts.js writes items with --as-items"  "--as-items"
has      "$readme" "README: fact items go through createChildNode"        "createChildNode"
has      "$readme" "README: fact items go through linkNodes"              "linkNodes"
matches  "$readme" "README: a fact is a child item of [LEDGER]"          "child item.*\[LEDGER\]|\[LEDGER\].*child item"
matches  "$readme" "README: the legacy comment form is named as legacy"   "legacy"

echo "== new statements: store-contract/references/store-contract.md"
has      "$contract" "contract: createChildNode is the fact item write"  "createChildNode"
has      "$contract" "contract: linkNodes is the fact link write"        "linkNodes"
has      "$contract" "contract: a fact item is not a note"               "A fact item is not a note"
matches  "$contract" "contract: the legacy form is named as legacy"      "legacy"
matches  "$contract" "contract: a fact is a child node of [LEDGER]"      "child node.*\[LEDGER\]|\[LEDGER\].*child node"

echo "== new statements: study-review/SKILL.md"
matches  "$review" "review: a fact is opened as its child item"         "child item"
matches  "$review" "review: the legacy comment form is named as legacy"  "legacy"
has      "$review" "review: items carry no Falsifiers or Volatile line" "not built"

echo "== DEC-001 in the spec names the Cites links"
decided="$(awk '/\*\*DEC-001\*\*/{f=1} f && /^  - decided:/{print; exit}' "$spec")"
options="$(awk '/\*\*DEC-001\*\*/{f=1} f && /^  - options:/{print; exit}' "$spec")"
if [ -z "$decided" ]; then
  bad "DEC-001 has a decided line"
else
  ok "DEC-001 has a decided line"
  if printf '%s\n' "$decided" | grep -Fq -- "what it affects"; then
    bad "DEC-001 decided line no longer says \"what it affects\""
  else
    ok "DEC-001 decided line no longer says \"what it affects\""
  fi
  if printf '%s\n' "$decided" | grep -Fq -- "linked to the issues its Cites field names, with a relates link (FR-121)"; then
    ok "DEC-001 decided line names the Cites links, with a relates link (FR-121)"
  else
    bad "DEC-001 decided line names the Cites links, with a relates link (FR-121)"
  fi
fi
if printf '%s\n' "$options" | grep -Fq -- "options: one child item per fact under the ledger, linked to what it affects; a comment per fact on the ledger, with text citations; a row per fact in a ledger document"; then
  ok "DEC-001 options list is unchanged (the record of what was considered)"
else
  bad "DEC-001 options list is unchanged (the record of what was considered)"
fi

echo
if [ "$failures" -eq 0 ]; then
  echo "docs items oracle: green"
  exit 0
fi
echo "docs items oracle: red ($failures check(s) failed)"
exit 1
