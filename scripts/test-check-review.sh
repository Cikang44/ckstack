#!/usr/bin/env bash
# Oracle for FR-011 slice 3: a study-review that finishes without its [REVIEW] node or its verdict fails the boundary check.
set -u
here="$(cd "$(dirname "$0")/.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
store="$here/skills/store-contract/scripts/study-store.ts"
check="$here/skills/evidence-study/scripts/check-review.js"
tmp="$(tmpdir)"
trap 'rm -rf "$tmp"' EXIT
seed() { # seed <out.json> <with-review:0|1>
  bun_eval '
    const fs = require("fs");
    const withReview = argv[1] === "1";
    const nodes = [
      {id: "1", title: "[STUDY] fixture", parent: null, labels: [], body: ""},
      {id: "3", title: "[LEDGER] Facts", parent: "1", labels: [], body: ""},
    ];
    if (withReview) nodes.push({id: "6", title: "[REVIEW] fixture", parent: "1", labels: [], body: ""});
    const notes = withReview ? [{nodeId: "6", id: "6-1", body: "Verdict: accept\nBasis: F1.1 checked\nNot checked: the quote gate", replyTo: null}] : [];
    fs.writeFileSync(argv[0], JSON.stringify({nodes, notes, documents: []}));
  ' "$1" "$2"
}
seed "$tmp/without.json" 0
seed "$tmp/with.json" 1
bun "$store" --seed "$tmp/s-without" "$tmp/without.json" >/dev/null || { echo "seed failed"; exit 1; }
bun "$store" --seed "$tmp/s-with" "$tmp/with.json" >/dev/null || { echo "seed failed"; exit 1; }
bun "$check" --store files --store-dir "$tmp/s-without" --root 1 >"$tmp/out1" 2>&1
[ $? -eq 1 ] || { echo "a study with no review passed the check"; cat "$tmp/out1"; exit 1; }
bun "$check" --store files --store-dir "$tmp/s-with" --root 1 >"$tmp/out2" 2>&1
[ $? -eq 0 ] || { echo "a study with a complete review failed the check"; cat "$tmp/out2"; exit 1; }
echo "study-review boundary: no review fails, a complete review passes"
