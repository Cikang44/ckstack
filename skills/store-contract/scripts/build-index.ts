#!/usr/bin/env bun
/**
 * Regenerates the study index from the study roots (FR-020, APIPE). The index is a document with a marked block:
 *
 *   <!-- index:start -->  ...generated table...  <!-- index:end -->
 *
 * Only that block is rewritten. Text outside the markers is hand text and is kept.
 *
 *   build-index.ts --store files --store-dir <folder> --print [--states <file.json>]
 *   build-index.ts --store itsaplan --project <key> --base <origin> --key-file <path> --write <doc id> [--states <file>]
 *
 * --print writes the block to stdout and writes nothing. --write <doc id> rewrites the block in that document
 * (compare-and-set on its version). --states is a JSON object mapping a root's identifier to its State text;
 * a root with no entry says "not recorded".
 *
 * A root's Map or report cell lists: the study maps (children of the study index, titled with the study's name);
 * the "Report" documents whose parent is one of those maps; and the [REPORT] children of the root.
 *
 * Exit 0: printed, written, or unchanged. Exit 2: the store, a read, the marker check or the arguments could not
 * be certified. Every failure exits 2 with a message; none prints a stack trace.
 */
import fs from "node:fs";
import { StoreError } from "./common.js";
// study-store.js is still JavaScript (converted in T-013), so TypeScript has no types for this import yet.
// @ts-expect-error TS7016: drop this directive when study-store.ts exists (T-013)
import { openStore } from "./study-store.js";
import { studyName, studyRules } from "./study-rules.js";

// The node and document records the store lists, and the calls this generator makes (store contract, section 3).
interface NodeRecord {
  id: string | number;
  identifier?: string | null;
  title: string;
  parent?: string | number | null;
}
interface DocRecord {
  id: string | number;
  title: string;
  parent?: string | number | null;
}
interface GeneratorStore {
  listNodes(query?: { parent?: string; labels?: string[] }): Promise<{ complete: boolean; nodes: NodeRecord[] }>;
  listDocuments(): Promise<{ complete: boolean; documents: DocRecord[] }>;
  readDocument(id: string): Promise<{ text?: string | null; version?: string | number | null }>;
  writeDocument(id: string, text: string, version: string | number | null | undefined): Promise<{ version?: string | number | null }>;
}

const args = process.argv.slice(2);
const arg = (name: string): string | undefined => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 ? args[i + 1] : undefined;
};

const START = "<!-- index:start -->";
const END = "<!-- index:end -->";

// A function declaration, not a const: TypeScript only treats a call as "never returns" (for definite assignment)
// when the callee is declared with an explicit type.
function fail(message: string): never {
  console.error(message);
  process.exit(2);
}

const label = (n: { identifier?: string | null; id: string | number }): string | number => n.identifier ?? n.id;
// The store's id is opaque (contract invariant 4): it is never matched in prose. A root is named by its identifier,
// or by its exact title, the same rule as check-study.ts.
const cell = (text: unknown): string => String(text).replace(/\|/g, "\\|");
const numberOf = (n: { identifier?: string | null; id: string | number }): number => {
  const m = /(\d+)$/.exec(String(label(n) ?? ""));
  return m ? Number(m[1]) : Number.POSITIVE_INFINITY;
};

async function main(): Promise<void> {
  const kind = arg("store");
  if (kind !== "files" && kind !== "itsaplan") {
    fail("usage: build-index.ts --store files --store-dir <folder> | --store itsaplan --project <key> --base <origin> --key-file <path>  (--print | --write <doc id>) [--states <file>]");
  }
  const writeId = arg("write");
  if (writeId !== undefined && writeId.startsWith("--")) fail("--write needs a document id, not a flag");
  if (writeId === undefined && !args.includes("--print")) fail("choose --print or --write <doc id>");

  let states: Record<string, string> = {};
  if (arg("states")) {
    try {
      states = JSON.parse(fs.readFileSync(arg("states")!, "utf8")) as Record<string, string>;
    } catch (error) {
      fail(`cannot read the states file: ${(error as Error).message}`);
    }
  }

  let store: GeneratorStore;
  try {
    const keyFile = arg("key-file");
    store = await openStore(
      kind === "files"
        ? { kind, dir: arg("store-dir") }
        : { kind, base: arg("base"), scope: arg("project"), key: keyFile ? fs.readFileSync(keyFile, "utf8").trim() : undefined },
    );
  } catch (error) {
    fail(error instanceof StoreError ? error.message : `cannot open the store: ${(error as Error).message}`);
  }

  const nodesRead = await store.listNodes();
  if (!nodesRead.complete) fail("cannot certify: the node list is incomplete");
  const docsRead = await store.listDocuments();
  if (!docsRead.complete) fail("cannot certify: the document list is incomplete");
  const nodes = nodesRead.nodes;
  const docs = docsRead.documents;

  const childrenOf = (id: string | number): NodeRecord[] => nodes.filter((n) => n.parent === id);

  // The index's children are the study maps; a map is titled with its study's name (FR-022).
  const indexIds = new Set(docs.filter((doc) => /^Study index/.test(doc.title)).map((doc) => String(doc.id)));
  const rules = studyRules({ nodes, docs, indexIds });
  const roots = rules.roots.sort((a, b) => numberOf(a) - numberOf(b) || String(label(a)).localeCompare(String(label(b))));
  const { mapsFor } = rules;
  const reportDocs = docs.filter((doc) => /^Report/.test(doc.title));

  const rows = roots.map((root) => {
    const kids = childrenOf(root.id);
    const ledger = kids.find((n) => /^\[LEDGER\]/.test(n.title));
    const maps = mapsFor(root);
    const mapIds = maps.map((d) => String(d.id));
    const reports = [
      ...reportDocs.filter((d) => mapIds.includes(String(d.parent))).map((d) => `report doc ${d.id}`),
      ...kids.filter((n) => /^\[REPORT\]/.test(n.title)).map((n) => `report ${label(n)}`),
    ];
    const parts = [...maps.map((d) => `doc ${d.id}`), ...reports];
    const name = studyName(root);
    const id = label(root);
    return `| ${cell(name)} | ${cell(id)} | ${ledger ? cell(label(ledger)) : "not found"} | ${parts.length ? parts.join("; ") : "not found"} | ${cell(states[String(id)] ?? "not recorded")} |`;
  });

  const block = [
    START,
    "Generated by `build-index.ts` from the study roots. Change a study in the store, then regenerate; do not edit this table by hand.",
    "",
    "| Study | Root | Ledger | Map or report | State |",
    "|---|---|---|---|---|",
    ...rows,
    END,
  ].join("\n");

  if (writeId === undefined) {
    process.stdout.write(`${block}\n`);
    process.exit(0);
  }

  let doc: { text?: string | null; version?: string | number | null };
  try {
    doc = await store.readDocument(String(writeId));
  } catch (error) {
    fail(error instanceof StoreError ? error.message : `cannot read doc ${writeId}: ${(error as Error).message}`);
  }
  const text = doc.text ?? "";
  const start = text.indexOf(START);
  const end = start < 0 ? -1 : text.indexOf(END, start);
  if (start < 0 || end < 0) fail(`no index markers in doc ${writeId}: add ${START} and ${END} where the table goes`);
  const next = text.slice(0, start) + block + text.slice(end + END.length);

  if (next === text) {
    console.log(`unchanged: doc ${writeId} already holds the index`);
    process.exit(0);
  }
  try {
    const written = await store.writeDocument(String(writeId), next, doc.version);
    console.log(`wrote doc ${writeId} version ${written.version}, ${roots.length} study root(s)`);
  } catch (error) {
    fail(error instanceof StoreError ? error.message : `write refused: ${(error as Error).message}`);
  }
  process.exit(0);
}

main().catch((error: unknown) => fail(`cannot complete: ${error instanceof StoreError ? error.message : (error as Error).message}`));
