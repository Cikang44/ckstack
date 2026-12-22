#!/usr/bin/env bash
# Oracle for the itsaplan path guard: an id that goes into an upstream URL path is letters, digits, dashes and underscores,
# at most 64 characters. Any other id is refused before a request is made, so it cannot reach another path on the origin
# with the project key attached (review finding: path traversal to the key). Checks, for the node read, the note read and
# the document read: a dotted id, a slash, an encoded slash, an empty id and a 65-character id are each refused with no
# request made. An ordinary id still reads, and a 64-character id and a dashed identifier are accepted.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/guard.mjs" <<'JS'
import path from "node:path";
import { pathToFileURL } from "node:url";

const [repo] = process.argv.slice(2);
const { itsaplanStore } = await import(pathToFileURL(path.join(repo, "skills/store-contract/itsaplan/adapter.ts")).href);

let calls = [];
const fetchImpl = async (url) => {
  calls.push(String(url));
  return new Response(JSON.stringify({ id: 272, title: "fixture", description: "", parentId: null, notes: [] }), {
    status: 200,
    headers: { "content-type": "application/json" },
  });
};
const store = itsaplanStore({ base: "https://itsaplan.example.invalid", scope: "APIPE", key: "fixture-key", fetchImpl });

let fails = 0;
const expect = (name, ok) => {
  if (ok) console.log(`ok   ${name}`);
  else {
    console.log(`FAIL ${name}`);
    fails += 1;
  }
};

const bad = ["../../admin/x", "1/../2", "1%2F..", "a/b", "", "x".repeat(65)];
const reads = [
  ["node read", (id) => store.readNode(id)],
  ["note read", (id) => store.listNotes(id)],
  ["document read", (id) => store.readDocument(id)],
];
for (const id of bad) {
  for (const [label, call] of reads) {
    calls = [];
    let refused = false;
    try {
      await call(id);
    } catch (error) {
      refused = /is not an itsaplan id/.test(String(error?.message ?? ""));
    }
    expect(`${label} refuses a bad id (length ${id.length}) before any request`, refused && calls.length === 0);
  }
}

calls = [];
const plain = await store.readNode("272");
expect("a plain id reads, and its request goes to the issue path", String(plain.id) === "272" && calls.length === 1 && calls[0].endsWith("/api/issues/272"));

calls = [];
await store.readNode("APIPE-272");
expect("a dashed identifier is accepted", calls.length === 1 && calls[0].endsWith("/api/issues/APIPE-272"));

calls = [];
await store.readNode("x".repeat(64));
expect("a 64-character id is accepted", calls.length === 1);

process.exit(fails === 0 ? 0 : 1);
JS

if bun "$tmp/guard.mjs" "$here"; then
  echo "itsaplan path-id guard: green"
  exit 0
fi
echo "itsaplan path-id guard: failed"
exit 1
