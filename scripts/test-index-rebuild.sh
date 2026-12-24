#!/usr/bin/env bash
# Oracle for FR-009 (APIPE): the files store's derived index is rebuilt from the Markdown files, and query results
# after a rebuild match those before it. Seeds a store, records the results of entries-by-parent, entries-by-label
# and FTS trigram queries, deletes index.sqlite, reopens the store, and asserts the same results.
set -u
here="$(cd "$(dirname "$0")/.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
facade="$here/skills/store-contract/scripts/study-store.ts"
tmp="$(tmpdir)"
trap 'rm -rf "$tmp"' EXIT
store="$tmp/store"

fail() { echo "FAIL $1"; [ -n "${2:-}" ] && cat "$2"; exit 1; }

# 1. Seed: two roots' worth of structure, labels, a state and an initiative, a document and a note.
cat > "$tmp/seed.json" <<'JSON'
{"nodes":[
 {"id":"100","identifier":"APIPE-100","title":"Root study","parent":null,"labels":[],"body":"root body"},
 {"id":"101","identifier":"APIPE-101","title":"Charter","parent":"100","labels":["risk"],"body":"Question: does the ledgerwords index hold?"},
 {"id":"102","identifier":"APIPE-102","title":"Ledger","parent":"100","labels":["risk","api"],"body":"ledgerwords fact one"},
 {"id":"103","identifier":"APIPE-103","title":"Child task","parent":"101","labels":["api"],"body":"nothing to see","state":"started","initiative":"I-1"}],
 "documents":[{"id":"200","title":"registry note","parent":"100","text":"registry text for the store","version":1}],
 "notes":[{"nodeId":"101","id":"101-1","body":"bridge comment about ledgerwords"}]}
JSON
bun "$facade" --seed "$store" "$tmp/seed.json" >/dev/null || fail "seed the store"

# 2. The queries. The same script runs before and after the rebuild; it writes the results as JSON.
cat > "$tmp/query.mjs" <<'JS'
import fs from "node:fs";
const { openStore } = await import(process.env.FACADE);
const store = await openStore({ kind: "files", dir: process.env.STORE_DIR });
const out = {
  nodesByParentRoots: await store.listNodes({ parent: null }),
  nodesByParent100: await store.listNodes({ parent: "100" }),
  nodesByParent101: await store.listNodes({ parent: "101" }),
  nodesByLabelRisk: await store.listNodes({ labels: ["risk"] }),
  nodesByTwoLabels: await store.listNodes({ labels: ["risk", "api"] }),
  documentsByParent: await store.listDocuments({ parent: "100" }),
  searchNodesTrigram: await store.searchNodes("ledgerwords"),
  searchNodesPartial: await store.searchNodes("ledgerwords zzzz"),
  searchNodesShortWord: await store.searchNodes("on"),
  searchDocumentsTrigram: await store.searchDocuments("registry"),
  searchNotesTrigram: await store.searchNotes("ledgerwords"),
};
store.close();
fs.writeFileSync(process.env.OUT, `${JSON.stringify(out, null, 2)}\n`);
JS
query() { FACADE="$facade" STORE_DIR="$store" OUT="$1" bun "$tmp/query.mjs" || fail "query run ($1)"; }

# 3. Record the results from the index built on the first open after seeding.
query "$tmp/before.json"

# 4. Delete the derived index and reopen the store; the index is rebuilt from the Markdown files.
rm -f "$store/index.sqlite" "$store/index.sqlite-wal" "$store/index.sqlite-shm" "$store/index.sqlite-journal"
[ ! -e "$store/index.sqlite" ] || fail "index.sqlite removed"
query "$tmp/after.json"
[ -e "$store/index.sqlite" ] || fail "index.sqlite rebuilt on reopen"

# 5. The results are non-empty, so the comparison is not vacuous, and the rebuilt results equal the recorded ones.
bun_eval '
  const fs = require("node:fs");
  const before = JSON.parse(fs.readFileSync(argv[0], "utf8"));
  const ids = (rows) => rows.map((r) => r.id);
  const expect = (ok, what) => { if (!ok) { console.error(`FAIL ${what}`); process.exit(1); } };
  expect(ids(before.nodesByParent100.nodes).join() === "101,102", "entries by parent 100 are 101 and 102");
  expect(ids(before.nodesByParent101.nodes).join() === "103", "entries by parent 101 are 103");
  expect(ids(before.nodesByLabelRisk.nodes).join() === "101,102", "entries by label risk are 101 and 102");
  expect(ids(before.nodesByTwoLabels.nodes).join() === "102", "entries with labels risk and api are 102");
  expect(before.searchNodesTrigram.ids.join() === "101,102", "FTS trigram MATCH finds 101 and 102");
  expect(before.searchDocumentsTrigram.ids.join() === "200", "FTS trigram MATCH finds document 200");
  expect(before.searchNotesTrigram.notes.length === 1, "FTS trigram MATCH finds the note");
' "$tmp/before.json" || exit 1
echo "ok   before: entries by parent and label, and FTS queries, return the expected rows"

if cmp -s "$tmp/before.json" "$tmp/after.json"; then
  echo "ok   after the index is deleted and rebuilt, every query returns the same results"
else
  echo "FAIL query results changed after the index was rebuilt"
  diff "$tmp/before.json" "$tmp/after.json" || true
  exit 1
fi

echo "PASS test-index-rebuild"
