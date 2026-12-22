#!/usr/bin/env bash
# T-007 oracle for skills/evidence-study/references/itsaplan-object-model.md: the reference states facts as they are built,
# as child items of the [LEDGER] item (FR-120 to FR-126, FR-134), and no longer as comments. It fails while a stale
# statement remains (facts as comments, one item per fact, a fact-comment rule), and passes once the stale statements are
# gone and the new ones are present. The grep checks are a floor. The text itself must also be read in full.
# Exit 0 green, 1 red.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
ref="$here/../references/itsaplan-object-model.md"
if [ ! -f "$ref" ]; then
  echo "FAIL  reference missing: $ref"
  exit 1
fi

failures=0
ok()  { echo "ok    $1"; }
bad() { echo "FAIL  $1"; failures=$((failures + 1)); }

# A stale statement: the fixed string must not appear anywhere in the reference (case-insensitive).
absent() { # label, fixed string
  if grep -Fiq -- "$2" "$ref"; then bad "$1 (stale text still present: \"$2\")"; else ok "$1"; fi
}
# A new statement: the fixed string must appear (case-sensitive, so the exact form is kept).
has() { # label, fixed string
  if grep -Fq -- "$2" "$ref"; then ok "$1"; else bad "$1 (missing: \"$2\")"; fi
}
# A new statement: an extended regex must match some line (case-insensitive).
matches() { # label, ERE
  if grep -Eiq -- "$2" "$ref"; then ok "$1"; else bad "$1 (no line matches /$2/)"; fi
}

echo "== stale statements: facts as comments, removed"
absent "no 'facts are comments' (heading, §2b, §3 prose)"              "facts are comments"
absent "no 'every fact is a comment' (the §2b tree)"                    "every fact is a comment"
absent "no 'One issue per fact' anti-pattern (§8)"                      "one issue per fact"
absent "no 'one item per fact' in the do-not-create list (§2)"          "one item per fact"
absent "no 'Comment on the [LEDGER] issue' fact row (§2, row 4)"        '**Comment** on the `[LEDGER]` issue'
absent "no 'Fact | comment on it' porting row (§9)"                     "| Fact | comment on it"
absent "no 'fact comment' naming (§4, §5, §6, §7)"                      "fact comment"
absent "no 'fact-comment' naming (§4)"                                  "fact-comment"
absent "no 'one comment per fact' ledger rule"                          "one comment per fact"
absent "no 'append F* comments' lifecycle step (§6)"                    "append F* comments"
absent "no 'append a supersession comment' grade rule (§7)"             "append a **supersession comment**"
absent "no 'append superseding comment' correction row (§6)"           "append superseding comment"
absent "no 'New comment carrying supersedes' supersession row (§2)"    "carrying \`supersedes"
absent "no 'Apply grade labels to the [LEDGER]' rule (§5)"              "apply grade labels to"
absent "no 'comments carry no labels' (§5)"                             "comments carry no labels"
absent "no 'comment + volatile label on [LEDGER]' (§3)"                 'comment + `volatile`'
absent "no 'Fact-as-comment' option (§3)"                               "Fact-as-comment"
absent "no '186 facts are not 186 cards' rationale (§1)"                "186 facts are not 186 cards"
absent "no 'board with 5 + k cards' arithmetic (§3)"                    "5 + k cards"
absent "no 'board unusable' rationale (§8)"                             "board unusable"
absent "no 'measurably harms' inference (§10)"                          "measurably harms"
absent "no 'facts as comments' anti-pattern (§8)"                       "facts as comments"
absent "no 'Convention C' verdict row (§8b)"                            "| C | comments on"
absent "no 'use convention C' rule (§8b)"                               "use convention C"

echo "== new statements: facts are child items of the ledger, as built"
matches "a fact is a child item of the [LEDGER]"                         "fact.*child item.*LEDGER|child item.*LEDGER.*fact"
matches "the item's title opens with the fact's ID"                      "title (opens|starts) with"
matches "each cited issue gets one relates link"                         "relates.*Cites|Cites.*relates"
has     "keyed citation form, as the validator reads it"                 "F16 [APIPE-539]"
matches "a bare citation of an item-held fact is a defect"               "bare.*defect|defect.*bare"
matches "the writer refuses and names the fact"                          "refus.*nam|nam.*refus"
matches "a rerun resumes: creates no second item"                        "resum"
matches "a missing cited issue is refused"                               "cit.*(missing|not an item|not in the store)|(missing|not an item|not in the store).*cit"
matches "the legacy form is a comment held on the ledger"                "legacy.*comment|comment.*legacy"
has     "legacy rule cites FR-126"                                       "FR-126"
has     "keyed citation rule cites FR-124"                               "FR-124"
matches "the child filter (parentId) is kept"                            "parentId"
matches "nothing excludes children from the project list (FR-134)"      "FR-134"
matches "the item column is the completed column"                        "completed column"
matches "post-facts.js --as-items is named"                              "as-items"
matches "findings comments are kept as comments"                         "findings comment"
matches "counters comments are kept as comments"                         "counters comment"

echo "== not built: what the code does not do for items is said plainly"
matches "the 'not built' marker is used"                                 "not built"
matches "supersession of an item-held fact is not built"                 "supersession.*not built|not built.*supersession"
matches "grade labels on items are not built"                            "label.*not built|not built.*label"
matches "volatile and re-verify are not built for items"                 "volatile.*not built|not built.*volatile|re-verify.*not built|not built.*re-verify"
matches "the relates-link UI check is not verified (A3, APIPE-537)"      "APIPE-537.*not|not.*APIPE-537"

echo
if [ "$failures" -eq 0 ]; then
  echo "object-model items oracle: green"
  exit 0
fi
echo "object-model items oracle: red ($failures check(s) failed)"
exit 1
