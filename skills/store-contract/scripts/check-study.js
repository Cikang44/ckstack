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
const isRoot = (n) => (n.parent === null || n.parent === undefined) && /^\[STUDY\]/.test(n.title);
const tokensOf = (n) => [n.identifier, n.id].filter((t) => t !== null && t !== undefined && t !== "").map(String);
const label = (n) => n.identifier ?? n.id;
const escapeRe = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
// A map names its root by identifier or by the root's exact title (maps in this project link by title). The store's
// id is opaque and is never matched in prose: a bare "1" in a map is not a mention of the root whose id is 1.
const namesIn = (text, n) =>
  (n.identifier ? new RegExp(`(^|[^A-Za-z0-9-])${escapeRe(String(n.identifier))}(?![0-9])`).test(text) : false) ||
  (n.title !== "" && text.includes(n.title));
// A map is its root's when its title names the root. A map whose title names no root is attributed by its text.
// The rule is the same as build-index.js (FR-020), so the index and the checker agree.
const mapsFor = (root, maps) => {
  const titleNamesARoot = (m) => roots.some((r) => namesIn(m.title ?? "", r));
  return maps.filter((m) => namesIn(m.title ?? "", root) || (!titleNamesARoot(m) && namesIn(m.text ?? "", root)));
};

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

// Documents that may hold a map or an index are read in full; the others are not needed.
const readDoc = async (d) => store.readDocument(d.id);
const mapDocs = [];
const indexDocs = [];
for (const d of docs) {
  if (/^Study map/.test(d.title)) mapDocs.push(await readDoc(d));
  if (/^Study index/.test(d.title)) indexDocs.push(await readDoc(d));
}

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

  if (!mapsFor(root, mapDocs).length) defects.push(`no map for ${name}`);

  if (indexDocs.length && !indexCells.some((cell) => tokensOf(root).includes(cell))) {
    defects.push(`no index row for ${name}`);
  }
}

// Check 3, the other direction: an index row must name a root.
for (const cell of indexCells) {
  if (!roots.some((root) => tokensOf(root).includes(cell))) defects.push(`index row ${cell} names no study root`);
}

// Check 4: every parentless node is a study root or carries a backlog, deferred or fr label.
for (const n of nodes) {
  if (n.parent !== null && n.parent !== undefined) continue;
  if (isRoot(n)) continue;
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
const mapDocIds = new Set(docs.filter((d) => /^Study map/.test(d.title)).map((d) => String(d.id)));
for (const d of docs.filter((doc) => /^(Report|Appendix)\b/.test(doc.title))) {
  if (!mapDocIds.has(String(d.parent))) defects.push(`document "${d.title}" is not under a study map`);
}

if (defects.length) {
  for (const defect of defects) console.log(`DEFECT: ${defect}`);
  process.exit(1);
}
console.log(`study structure complete: ${roots.length} study root(s) checked`);
process.exit(0);
