#!/usr/bin/env node
/**
 * Boundary check for study-review: a finished review leaves a [REVIEW] node under the study root,
 * with a verdict note and a "Not checked" note. Reads through the store contract; writes nothing.
 *
 *   check-review.js --root <studyNodeId> [--store files --store-dir DIR | --store itsaplan --project KEY --base URL --key-file PATH]
 *
 * An itsaplan store also takes --key-file <path>, the file holding the project's key.
 *
 * Exit 0: the review is stored. Exit 1: it is not. Exit 2: the store could not be read.
 */
import { join } from "node:path";
import { openStore, readKey, StoreError } from "../../store-contract/scripts/study-store.ts";

const args = process.argv.slice(2);
const arg = (name) => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 ? args[i + 1] : undefined;
};

const root = arg("root");
if (!root) {
  console.error("usage: check-review.js --root <studyNodeId> [--store files --store-dir DIR | --store itsaplan ...]");
  process.exit(2);
}

const kind = arg("store");
if (kind !== "files" && kind !== "itsaplan") {
  console.error("choose a store: --store files --store-dir <folder>, or --store itsaplan --project <key> --base <url> --key-file <path>");
  process.exit(2);
}

let store;
try {
  store = kind === "files" ? await openStore({ kind, dir: arg("store-dir") }) : await openStore({ kind: "itsaplan", base: arg("base"), scope: arg("project"), key: readKey(arg("key-file")) });
} catch (error) {
  console.error(error instanceof StoreError ? error.message : `cannot open the store: ${error.message}`);
  process.exit(2);
}
console.error(`store: ${store.describe()}`);

try {
  const reviews = (await store.listNodes()).nodes.filter((n) => n.parent === String(root) && n.title.startsWith("[REVIEW]"));
  if (reviews.length === 0) {
    console.log(`DEFECT: no [REVIEW] node under study ${root}`);
    process.exit(1);
  }
  const bodies = [];
  for (const review of reviews) {
    const listed = await store.listNotes(review.id);
    if (!listed.complete) {
      console.error(`cannot certify ${review.id}: the notes read is incomplete`);
      process.exit(2);
    }
    bodies.push(...listed.notes.map((n) => n.body));
  }
  const missing = [];
  if (!bodies.some((b) => /^Verdict:/m.test(b))) missing.push("a Verdict note");
  if (!bodies.some((b) => /^Not checked:/m.test(b))) missing.push("a Not checked note");
  if (missing.length) {
    console.log(`DEFECT: the [REVIEW] node has no ${missing.join(" and no ")}`);
    process.exit(1);
  }
  console.log(`review stored: ${reviews.length} [REVIEW] node(s) under study ${root}, with a verdict and a Not checked note`);
} catch (error) {
  console.error(`cannot read the store: ${error.message}`);
  process.exit(2);
}
