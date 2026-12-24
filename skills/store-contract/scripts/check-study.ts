#!/usr/bin/env bun
/**
 * The study structure checker (FR-017, APIPE-278; decision D3 option A, APIPE-277). Read-only: it reads the store
 * through the contract's list and read operations and writes nothing.
 *
 *   check-study.ts --store files --store-dir <folder>
 *   check-study.ts --store itsaplan --project <key> --base <origin>
 *
 * Checks, for every study root (a parentless node titled [STUDY]):
 *   1. a [LEDGER] child exists, and a study map exists: a document under the study index titled exactly the study's name (check 3b);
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
import os from "node:os";
import path from "node:path";
import { StoreError } from "./common.js";
// study-store.js is still JavaScript (converted in T-013), so TypeScript has no types for this import yet.
import { openStore } from "./study-store.js";
import { isRoot, studyName, studyRules } from "./study-rules.js";

// The node and document records the store lists, and the reads this checker makes (store contract, section 3).
interface NodeRecord {
  id: string | number | null;
  identifier?: string | null;
  title: string;
  parent?: string | number | null;
  state?: string | null;
  labels?: (string | null)[] | null;
}
interface DocRecord {
  id: string | number | null;
  title: string;
  parent?: string | number | null;
}
interface NoteRecord {
  body: string;
}
interface CheckerStore {
  describe(): string;
  listNodes(query?: { parent?: string; labels?: string[] }): Promise<{ complete: boolean; nodes: NodeRecord[] }>;
  listDocuments(): Promise<{ complete: boolean; documents: DocRecord[] }>;
  readNode(id: string | number | null): Promise<{ body?: string | null }>;
  readDocument(id: string | number | null): Promise<{ id?: string | number | null; text?: string | null }>;
  listNotes(id: string | number | null): Promise<{ complete: boolean; notes: NoteRecord[] }>;
}

const args = process.argv.slice(2);
const arg = (name: string): string | undefined => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 ? args[i + 1] : undefined;
};

const kind = arg("store");
if (kind !== "files" && kind !== "itsaplan") {
  console.error("usage: check-study.ts --store files --store-dir <folder> | --store itsaplan --project <key> --base <origin>");
  process.exit(2);
}

// FR-108: the tracker is reached through the store daemon, which holds the key; this CLI reads none.
function daemonStore(project: string, base: string | undefined) {
  if (!project || !base) throw new StoreError("the itsaplan store needs a project and a base (the origin)");
  const home = process.env.CKSTACK_DAEMON_HOME ?? path.join(os.homedir(), ".ckstack", "store-daemon");
  const config = path.join(home, "config.json");
  const port: number = fs.existsSync(config) ? (JSON.parse(fs.readFileSync(config, "utf8")).port ?? 47964) : 47964;
  const tokenFile = path.join(home, "token");
  const token = fs.existsSync(tokenFile) ? fs.readFileSync(tokenFile, "utf8").trim() : "";
  const call = async (tool: string, args: Record<string, unknown>): Promise<any> => {
    const response = await fetch(`http://127.0.0.1:${port}/mcp`, {
      method: "POST",
      headers: { "content-type": "application/json", accept: "application/json", authorization: `Bearer ${token}` },
      body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: tool, arguments: { ...args, store: { kind: "itsaplan", project, base } } } }),
    }).catch((error) => {
      throw new StoreError(`the store daemon is not reachable on 127.0.0.1:${port}: ${(error as Error).message}; start it with bun skills/store-contract/scripts/store-daemon.ts`);
    });
    const reply = await response.json();
    if (reply.error) throw new StoreError(reply.error.message);
    if (reply.result.isError) throw new StoreError(reply.result.content[0].text);
    return JSON.parse(reply.result.content[0].text);
  };
  return {
    kind: "itsaplan",
    describe: () => `itsaplan project ${project}`,
    listNodes: (query: object = {}) => call("store_list_nodes", { ...query }),
    readNode: (id: unknown) => call("store_read_node", { id: String(id) }),
    listNotes: (nodeId: unknown) => call("store_list_notes", { nodeId: String(nodeId) }),
    appendNote: (nodeId: unknown, body: string, opts: { replyTo?: string | null } = {}) => call("store_append_note", { nodeId: String(nodeId), body, replyTo: opts.replyTo ?? null }),
    listDocuments: (query: object = {}) => call("store_list_documents", { ...query }),
    readDocument: (id: unknown) => call("store_read_document", { id: String(id) }),
    writeDocument: (id: unknown, text: string, version: number) => call("store_write_document", { id: String(id), text, version }),
  };
}

let store: CheckerStore;
try {
  store = kind === "files" ? await openStore({ kind, dir: arg("store-dir") }) : daemonStore(arg("project") ?? "", arg("base"));
} catch (error) {
  console.error(error instanceof StoreError ? error.message : `cannot open the store: ${(error as Error).message}`);
  process.exit(2);
}
console.error(`store: ${store.describe()}`);

const uncertified = (what: string): never => {
  console.error(`cannot certify: ${what}`);
  process.exit(2);
};

// A store read that throws (an unreachable itsaplan base, a files store that cannot be read) means the store cannot
// be certified (FR-012). Each read the checker makes goes through this wrapper, so the error is reported as one line
// on standard error with exit 2, not as an uncaught exception with a stack trace (which Node exits with status 1).
// The defect rules are unchanged: only a read that throws is affected.
const READS = ["listNodes", "listDocuments", "readNode", "readDocument", "listNotes"] as const;
type ReadName = (typeof READS)[number];
const guarded = store as unknown as Record<ReadName, (...readArgs: unknown[]) => Promise<unknown>>;
for (const name of READS) {
  const read = guarded[name].bind(store);
  guarded[name] = async (...readArgs: unknown[]) => {
    try {
      return await read(...readArgs);
    } catch (error) {
      const first = String((error as Error | null)?.message ?? error).split("\n")[0];
      console.error(`cannot certify: the store could not be read (${name}): ${first}`);
      process.exit(2);
    }
  };
}

const BACKLOG_LABELS = ["backlog", "deferred", "fr"];
const tokensOf = (n: { identifier?: string | null; id: string | number | null }): string[] =>
  [n.identifier, n.id].filter((t) => t !== null && t !== undefined && t !== "").map(String);
const label = (n: { identifier?: string | null; id: string | number | null }): string | number | null => n.identifier ?? n.id;
const escapeRe = (s: string): string => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

// The index's root column: the first table whose header has a "Root" cell.
function indexRootCells(text: string): string[] | null {
  const rows = text.split("\n").filter((line) => line.trim().startsWith("|")).map((line) => line.split("|").slice(1, -1).map((c) => c.trim()));
  const header = rows.findIndex((cells) => cells.includes("Root"));
  if (header < 0) return null;
  const col = rows[header]!.indexOf("Root");
  return rows.slice(header + 1).filter((cells) => !/^[-:\s]+$/.test(cells.join(""))).map((cells) => cells[col] ?? "");
}

const defects: string[] = [];

const nodesRead = await store.listNodes();
if (!nodesRead.complete) uncertified("the node list is incomplete");
const docsRead = await store.listDocuments();
if (!docsRead.complete) uncertified("the document list is incomplete");
const nodes = nodesRead.nodes;
const docs = docsRead.documents;

const childrenOf = (id: string | number | null): NodeRecord[] => nodes.filter((n) => n.parent === id);

// The study index is read in full, because it holds the root table. Its children are the study maps.
const indexDocs: { id?: string | number | null; text?: string | null }[] = [];
for (const d of docs) if (/^Study index/.test(d.title)) indexDocs.push(await store.readDocument(d.id));
const indexIdSet = new Set(indexDocs.map((d) => String(d.id)));
const underIndex = docs.filter((d) => indexIdSet.has(String(d.parent)));
const { roots, parentStudyOf, mapsFor } = studyRules({ nodes, docs, indexIds: indexIdSet });

// Checks 1 to 3, per root.
const indexCells = indexDocs.map((d) => indexRootCells(d.text ?? "")).filter((c): c is string[] => c !== null).flat();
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

  if (!mapsFor(root).length) defects.push(`no map for ${name}: a study map is a document under the study index titled exactly "${name}"`);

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
  if ((n.labels ?? []).some((l) => BACKLOG_LABELS.includes(l as string))) continue;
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
