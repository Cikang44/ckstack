#!/usr/bin/env node
/**
 * The study structure checker (FR-017, APIPE-278; decision D3 option A, APIPE-277). Read-only: it reads the store
 * through the contract's list and read operations and writes nothing.
 *
 *   check-study.js --store files --store-dir <folder>
 *   check-study.js --store itsaplan --project <key> --base <origin> --key-file <path>
 *
 * Checks, for every study root (a parentless node titled [STUDY]):
 *   1. a [LEDGER] child exists, and a "Study map" document names the root;
 *   2. a [CHARTER] child exists, and its body is non-empty or it has a note;
 *   3. the "Study index" document has a row for the root, and every root row in the index names a real root.
 * Across the project:
 *   4. every parentless node is a study root or carries a backlog, deferred or fr label (accepted rule 5, APIPE-276);
 *   5. a "Study" document whose title cites an APIPE-N names a study root.
 *
 * Rule 5 is narrowed to titles beginning "Study": a document's study cannot be told from the store alone, so only
 * the titles that name a study are checked. Labels backlog, deferred and fr are not in the store vocabulary yet
 * (store contract, section 6), so until they are created every parentless non-study item is reported.
 *
 * Exit 0: complete. Exit 1: one or more DEFECT lines. Exit 2: the store or a read could not be certified.
 */
import fs from "node:fs";
import { openStore, StoreError } from "./study-store.js";

const args = process.argv.slice(2);
const arg = (name) => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 ? args[i + 1] : undefined;
};

const kind = arg("store");
if (kind !== "files" && kind !== "itsaplan") {
  console.error("usage: check-study.js --store files --store-dir <folder> | --store itsaplan --project <key> --base <origin> --key-file <path>");
  process.exit(2);
}

let store;
try {
  const keyFile = arg("key-file");
  store = await openStore(
    kind === "files"
      ? { kind, dir: arg("store-dir") }
      : { kind, base: arg("base"), scope: arg("project"), key: keyFile ? fs.readFileSync(keyFile, "utf8").trim() : undefined },
  );
} catch (error) {
  console.error(error instanceof StoreError ? error.message : `cannot open the store: ${error.message}`);
  process.exit(2);
}
console.error(`store: ${store.describe()}`);

const uncertified = (what) => {
  console.error(`cannot certify: ${what}`);
  process.exit(2);
};

const BACKLOG_LABELS = ["backlog", "deferred", "fr"];
// A study root is any [STUDY] node: a top-level study, or a study nested inside another study (FR-023).
const isRoot = (n) => /^\[STUDY\]/.test(n.title);
const tokensOf = (n) => [n.identifier, n.id].filter((t) => t !== null && t !== undefined && t !== "").map(String);
const label = (n) => n.identifier ?? n.id;
const escapeRe = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
// A study's name is its root's title without the [STUDY] tag. A study map is a child of the study index, and its title
// is exactly that name (FR-022): the index is the entry point, so the map carries no "Study map" prefix.
const studyName = (n) => n.title.replace(/^\[STUDY\]\s*/, "");

// The index's root column: the first table whose header has a "Root" cell.
function indexRootCells(text) {
  const rows = text.split("\n").filter((line) => line.trim().startsWith("|")).map((line) => line.split("|").slice(1, -1).map((c) => c.trim()));
  const header = rows.findIndex((cells) => cells.includes("Root"));
  if (header < 0) return null;
  const col = rows[header].indexOf("Root");
  return rows.slice(header + 1).filter((cells) => !/^[-:\s]+$/.test(cells.join(""))).map((cells) => cells[col] ?? "");
}

const defects = [];

const nodesRead = await store.listNodes();
if (!nodesRead.complete) uncertified("the node list is incomplete");
const docsRead = await store.listDocuments();
if (!docsRead.complete) uncertified("the document list is incomplete");
const nodes = nodesRead.nodes;
const docs = docsRead.documents;

const roots = nodes.filter(isRoot);
const childrenOf = (id) => nodes.filter((n) => n.parent === id);

// The study index is read in full, because it holds the root table. Its children are the study maps.
const indexDocs = [];
for (const d of docs) if (/^Study index/.test(d.title)) indexDocs.push(await store.readDocument(d.id));
const indexIdSet = new Set(indexDocs.map((d) => String(d.id)));
const underIndex = docs.filter((d) => indexIdSet.has(String(d.parent)));
// The study a root sits inside, if any. A top-level study has none.
const parentStudyOf = (root) =>
  root.parent === null || root.parent === undefined ? undefined : roots.find((r) => String(r.id) === String(root.parent));
// A top-level study's map is a child of the study index; a nested study's map is a child of its parent study's map.
const mapsFor = (root, depth = 0) => {
  if (depth > 50) return [];
  const parent = parentStudyOf(root);
  const homes = parent ? new Set(mapsFor(parent, depth + 1).map((d) => String(d.id))) : indexIdSet;
  return docs.filter((d) => d.title === studyName(root) && homes.has(String(d.parent)));
};

// Checks 1 to 3, per root.
const indexCells = indexDocs.map((d) => indexRootCells(d.text ?? "")).filter((c) => c !== null).flat();
if (roots.length && !indexDocs.length) defects.push("no study index document");
for (const root of roots) {
  const kids = childrenOf(root.id);
  const name = label(root);

  if (!kids.some((n) => /^\[LEDGER\]/.test(n.title))) defects.push(`no ledger for ${name}`);

  const charter = kids.find((n) => /^\[CHARTER\]/.test(n.title));
  if (!charter) {
    defects.push(`no charter for ${name}`);
  } else {
    const body = (await store.readNode(charter.id)).body ?? "";
    if (body.trim() === "") {
      const notes = await store.listNotes(charter.id);
      if (!notes.complete) uncertified(`the notes of charter ${label(charter)} are incomplete`);
      if (notes.notes.length === 0) defects.push(`charter ${label(charter)} has an empty body and no notes`);
    }
  }

  if (!mapsFor(root).length) defects.push(`no map for ${name}`);

  if (indexDocs.length && !indexCells.some((cell) => tokensOf(root).includes(cell))) {
    defects.push(`no index row for ${name}`);
  }
}

// Check 3, the other direction: an index row must name a root.
for (const cell of indexCells) {
  if (!roots.some((root) => tokensOf(root).includes(cell))) defects.push(`index row ${cell} names no study root`);
}

// Check 3b (FR-022): a study map is titled with its study's name and sits under the study index. The "Study map"
// prefix is not used, and nothing under the index is a page that names no study.
for (const d of docs) {
  if (/^Study map/.test(d.title)) defects.push(`document "${d.title}" uses the "Study map" prefix; name a study map after its study`);
}
for (const d of underIndex) {
  const named = roots.find((r) => studyName(r) === d.title);
  if (!named) defects.push(`document "${d.title}" is under the study index but names no study root`);
  else if (parentStudyOf(named)) defects.push(`document "${d.title}" is under the study index but its study sits inside another study; place it under that study's map`);
}

// Check 3c (FR-023): a study nested inside another sits inside a study, not inside some other node.
for (const root of roots) {
  if (root.parent === null || root.parent === undefined) continue;
  const parentNode = nodes.find((n) => String(n.id) === String(root.parent));
  if (!parentNode) defects.push(`study ${label(root)} sits inside a node the store does not hold`);
  else if (!isRoot(parentNode)) defects.push(`study ${label(root)} sits inside ${label(parentNode)}, which is not a study`);
}

// Check 4: every parentless node is a study root or carries a backlog, deferred or fr label.
for (const n of nodes) {
  if (n.parent !== null && n.parent !== undefined) continue;
  if (isRoot(n)) continue;
  if (n.state === "canceled") continue; // a canceled item is finished work; it needs no study home
  if ((n.labels ?? []).some((l) => BACKLOG_LABELS.includes(l))) continue;
  defects.push(`unparented ${label(n)}: not a study root and no backlog, deferred or fr label`);
}

// Check 5: a "Study" document that cites an APIPE-N must cite a study root.
for (const d of docs.filter((doc) => /^Study\b/.test(doc.title))) {
  for (const cited of d.title.match(/APIPE-\d+/g) ?? []) {
    const target = nodes.find((n) => n.identifier === cited);
    if (!target) defects.push(`document "${d.title}" cites ${cited}, which no node holds`);
    else if (!isRoot(target)) defects.push(`document "${d.title}" cites ${cited}, which is not a study root`);
  }
}

// Check 6 (FR-021): a study's Report or Appendix document is a child of a Study map document. Study documents hang
// off their map, so a reader finds a study's report from its map.
const mapDocIds = new Set(roots.flatMap((r) => mapsFor(r).map((d) => String(d.id))));
for (const d of docs.filter((doc) => /^(Report|Appendix)\b/.test(doc.title))) {
  if (!mapDocIds.has(String(d.parent))) defects.push(`document "${d.title}" is not under a study map`);
}

if (defects.length) {
  for (const defect of defects) console.log(`DEFECT: ${defect}`);
  process.exit(1);
}
console.log(`study structure complete: ${roots.length} study root(s) checked`);
process.exit(0);
