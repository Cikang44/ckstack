#!/usr/bin/env bash
# Oracle for FR-008: a store written before the change is read after it, with the same results.
# The fixture scripts/fixtures/store-pre-migration was written by the code before the change
# (study-store.js --seed, from a seed of five nodes, two documents and two notes). The expected results of
# listing its nodes and documents are recorded in scripts/fixtures/store-pre-migration.expected.json.
# This check copies the fixture to a temp folder, because opening a store may reconcile its index, and then
# reads the copy with the current code and compares the listings with the recorded ones.
set -u
here="$(cd "$(dirname "$0")/.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
store="$here/skills/store-contract/scripts/study-store.ts"
fixture="$here/scripts/fixtures/store-pre-migration"
expected="$here/scripts/fixtures/store-pre-migration.expected.json"
tmp="$(tmpdir)"
trap 'rm -rf "$tmp"' EXIT

[ -f "$fixture/study-store.json" ] || { echo "FAIL: fixture store missing at $fixture"; exit 1; }
[ -f "$expected" ] || { echo "FAIL: expected results missing at $expected"; exit 1; }
cp -a "$fixture" "$tmp/store"

cat > "$tmp/compare.mjs" <<'JS'
import assert from "node:assert/strict";
import fs from "node:fs";
import { pathToFileURL } from "node:url";
const [store, dir, expectedFile] = process.argv.slice(2);
const { createStore } = await import(pathToFileURL(store).href);
const s = createStore({ kind: "files", dir });
const actual = { nodes: await s.listNodes(), documents: await s.listDocuments() };
s.close();
const want = JSON.parse(fs.readFileSync(expectedFile, "utf8"));
try {
  assert.deepStrictEqual(actual, want);
} catch {
  console.error("FAIL: the current code lists the pre-change store differently from the recorded results");
  console.error("recorded: " + JSON.stringify(want));
  console.error("actual:   " + JSON.stringify(actual));
  process.exit(1);
}
console.log(`store backcompat: ${actual.nodes.nodes.length} nodes and ${actual.documents.documents.length} documents from the pre-change store match the recorded results`);
JS

bun "$tmp/compare.mjs" "$store" "$tmp/store" "$expected" || exit 1
echo "PASS: scripts/test-store-backcompat.sh"
