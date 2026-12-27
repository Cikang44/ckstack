#!/usr/bin/env bun
/**
 * The study store: the tooling-neutral surface that evidence-study's tools read and write through.
 *
 * The concepts and operations are defined in skills/store-contract/references/store-contract.md. This file is the contract in
 * code. Two adapters implement it:
 *   itsaplan  an It's a Plan project: REST reads, MCP writes
 *   files     a folder on disk: Markdown bodies, with a SQLite FTS5 index derived from them
 *
 * Shapes (every id is an opaque string; `parent` is an id or null):
 *   Node      { id, title, parent, labels, body }
 *   Note      { id, body, replyTo, createdAt }             append-only; a fact is a note
 *   Document  { id, title, parent, text, version }         writes compare `version`
 *
 * Reads that can silently truncate return `complete`. A false `complete` means part of the store
 * was not read, so a caller must not treat a missing item as absent.
 *
 * Tools use openStore(). On first use of a files store it checks the folder: if there is no store there,
 * it asks whether to create one here or in another folder. Without a terminal it fails and names the
 * options. createStore() never prompts.
 *
 * Self-test:  bun study-store.ts --self-test
 * Create:     bun study-store.ts --init <dir>
 * Fixture:    bun study-store.ts --seed <dir> <seed.json>
 */


/** The default folder of a file store: `.ckstack/` at the git root, or in the working directory outside git. */

import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import readline from "node:readline/promises";
import { readKey, StoreError } from "./common.js";
import { itsaplanStore } from "../itsaplan/adapter.js";
import { filesStore, filesStoreInitialised, initFilesStore } from "../files/adapter.js";

export { readKey, StoreError, filesStoreInitialised, initFilesStore };

export type FilesStore = ReturnType<typeof filesStore>;
export type ItsaplanStore = ReturnType<typeof itsaplanStore>;
export type Store = FilesStore | ItsaplanStore;
type StoreFor<K> = K extends "files" ? FilesStore : ItsaplanStore;
export type StoreOptions =
  | { kind: "itsaplan"; base?: string; scope?: string; key?: string; fetchImpl?: typeof fetch }
  | { kind: "files"; dir?: string; create?: boolean };
type Seed = { nodes?: any[]; documents?: any[]; notes?: { nodeId: string; id: string; body: string; replyTo?: string | null }[] };

export function defaultStoreDir(cwd = process.cwd()): string {
  let root = cwd;
  try {
    root = execFileSync("git", ["-C", cwd, "rev-parse", "--show-toplevel"], { stdio: ["ignore", "pipe", "ignore"] }).toString().trim() || cwd;
  } catch {
    root = cwd;
  }
  return path.join(root, ".ckstack");
}

export function createStore<K extends StoreOptions["kind"]>(options: Extract<StoreOptions, { kind: K }>): StoreFor<K>;
export function createStore(options: StoreOptions): Store {
  if (options.kind === "itsaplan") return itsaplanStore(options);
  if (options.kind === "files") {
    const dir = options.dir ?? defaultStoreDir();
    if (!filesStoreInitialised(dir)) {
      throw new StoreError(`no study store at ${path.resolve(dir)}; create it with --init, or use openStore`);
    }
    return filesStore({ ...options, dir });
  }
  throw new StoreError(`unknown store kind "${(options as { kind: string }).kind}"; expected itsaplan or files`);
}

/** The tools' entry point. A files store that does not exist yet is created here or elsewhere, on the user's word. */
export function openStore<K extends StoreOptions["kind"]>(options: Extract<StoreOptions, { kind: K }>, opts?: { ask?: (dir: string) => Promise<string> }): Promise<StoreFor<K>>;
export async function openStore(options: StoreOptions, { ask = askLocation }: { ask?: (dir: string) => Promise<string> } = {}): Promise<Store> {
  if (options.kind !== "files") return createStore(options);
  let dir = path.resolve(options.dir ?? defaultStoreDir());
  if (!filesStoreInitialised(dir)) {
    if (options.create) {
      initFilesStore(dir);
    } else if (process.stdin.isTTY) {
      dir = path.resolve(await ask(dir));
      if (!filesStoreInitialised(dir)) initFilesStore(dir);
    } else {
      throw new StoreError(
        `no study store at ${dir}. Create it with: bun study-store.ts --init ${dir}, or point --store-dir at an existing one.`,
      );
    }
  }
  return createStore({ ...options, dir });
}

/** Asks where the study store goes. Returns the folder to use. */
export async function askLocation(dir: string): Promise<string> {
  const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
  try {
    console.log(`No study store at ${dir}.`);
    console.log("  1) create it here");
    console.log("  2) create it in another folder");
    console.log("  3) cancel");
    const choice = (await rl.question("Choose [1]: ")).trim() || "1";
    if (choice === "1") return dir;
    if (choice === "2") {
      const other = (await rl.question("Folder for the study store: ")).trim();
      if (!other) throw new StoreError("no folder given: no study store was created");
      return other;
    }
    if (choice === "3") throw new StoreError("cancelled: no study store was created");
    throw new StoreError(`unknown choice "${choice}": no study store was created`);
  } finally {
    rl.close();
  }
}

/** Fixture and first-run helper: creates the store in <dir> and writes the seed's nodes, documents and notes. */
export async function seedStore(dir: string, seed: Seed): Promise<void> {
  const store = await openStore({ kind: "files", dir, create: true });
  try {
    for (const n of seed.nodes ?? []) await store.createNode(n);
    for (const d of seed.documents ?? []) await store.createDocument(d);
    for (const n of seed.notes ?? []) await store.importNote(n.nodeId, n.id, n.body, n.replyTo ?? null, { index: false });
  } finally {
    store.close();
  }
}

// ---------------------------------------------------------------- self-test

async function selfTest(): Promise<void> {
  const base = fs.mkdtempSync(path.join(os.tmpdir(), "study-store-"));
  const home = path.join(base, "study");
  const check = (condition: boolean, message: string) => {
    if (!condition) throw new Error(`self-test failed: ${message}`);
  };

  // First use: a folder with no store is refused by createStore, and openStore creates it on request.
  let refused = false;
  try {
    createStore({ kind: "files", dir: home });
  } catch (error) {
    refused = error instanceof StoreError;
  }
  check(refused, "createStore refuses a folder with no store");
  const first = await openStore({ kind: "files", dir: home, create: true });
  await first.createNode({ id: "1", title: "[STUDY] fixture" });
  await first.createNode({ id: "2", title: "[LEDGER] Facts", parent: "1", labels: ["ledger", "fact"] });
  first.close();

  const store = createStore({ kind: "files", dir: home });
  const nodes = await store.listNodes();
  check(nodes.complete && nodes.nodes.length === 2, "listNodes returns both nodes, complete");
  check((await store.readNode("2")).parent === "1", "readNode keeps the parent id");
  check((await store.listNodes({ labels: ["ledger", "fact"] })).nodes.map((n) => n.id).join() === "2", "a label filter needs every label");
  check((await store.listNodes({ labels: ["ledger", "missing"] })).nodes.length === 0, "a missing label matches nothing");
  check((await store.listNodes({ parent: "1" })).nodes.map((n) => n.id).join() === "2", "a parent filter");
  // A node carries its state (contract section 2): a canceled item is readable as canceled, and an unset state is null.
  await store.createNode({ id: "77", title: "[DEFERRED] stateful", parent: null, labels: [], state: "canceled", body: "" });
  const stated = (await store.listNodes()).nodes.find((n) => n.id === "77");
  check(stated !== undefined && stated.state === "canceled", "listNodes carries a node's state");
  check((await store.listNodes()).nodes.find((n) => n.id === "2")!.state === null, "a node with no state reads as null");
  // A node carries the initiative it belongs to (FR-025): an initiative is a grouping of delivery items, not a parent.
  await store.createNode({ id: "78", title: "[FR-025] initiative fixture", parent: null, labels: [], initiative: "1", body: "" });
  const grouped = (await store.listNodes()).nodes.find((n) => n.id === "78");
  check(grouped !== undefined && grouped.initiative === "1", "listNodes carries a node's initiative");
  check((await store.listNodes()).nodes.find((n) => n.id === "2")!.initiative === null, "a node with no initiative reads as null");

  check((await store.listNotes("2")).notes.length === 0, "an empty ledger lists no notes");
  const one = await store.appendNote("2", "**F1** first fact");
  await store.appendNote("2", "**F2** second fact", { replyTo: one.id });
  const ledger = await store.listNotes("2");
  check(ledger.notes.length === 2 && ledger.notes[1].replyTo === one.id, "appended notes keep order and replyTo");

  const hit = await store.searchNotes("second fact");
  check(hit.partial === false && hit.notes.length === 1 && hit.notes[0].id === ledger.notes[1].id, "search finds a note that has every word");
  const noFallback = await store.searchNotes("second banana");
  check(noFallback.partial === false && noFallback.notes.length === 0, "notes match whole: no fallback to partial matches");
  const nodeFallback = await store.searchNodes("ledger banana");
  check(nodeFallback.partial === true && nodeFallback.ids.includes("2"), "nodes fall back to some-word matches, flagged partial");
  check((await store.searchNodes("LEDGER")).ids.includes("2") && (await store.searchNodes("edg")).ids.includes("2"), "search is case-insensitive and matches inside words");

  await store.createDocument({ id: "5", title: "Study map", text: "map v1" });
  const doc = await store.readDocument("5");
  check(doc.text === "map v1" && doc.version === 1, "readDocument returns text and version");
  check((await store.searchDocuments("map")).ids.join() === "5", "search finds a document");
  // Document parents form a tree (contract invariant 7): a child carries its parent and is listed under it.
  await store.createDocument({ id: "6", title: "Report — study", parent: "5", text: "report" });
  check((await store.readDocument("6")).parent === "5", "readDocument keeps a document's parent");
  check((await store.listDocuments({ parent: "5" })).documents.map((d) => d.id).join() === "6", "listDocuments({parent}) returns the children of a document");
  await store.writeDocument("5", "map v2", 1);
  let stale = false;
  try {
    await store.writeDocument("5", "stale", 1);
  } catch (error) {
    stale = error instanceof StoreError;
  }
  check(stale, "a stale version is refused");
  check((await store.readDocument("5")).text === "map v2", "the accepted write is stored");

  // The index is derived: deleting it rebuilds it from the files.
  store.close();
  fs.rmSync(path.join(home, "index.sqlite"));
  const rebuilt = createStore({ kind: "files", dir: home });
  check((await rebuilt.searchNotes("second fact")).notes.length === 1, "the index is rebuilt from the files");

  // A file edited by hand is picked up when the store is opened.
  rebuilt.close();
  const nodeFile = path.join(home, "nodes", "2.md");
  fs.writeFileSync(nodeFile, fs.readFileSync(nodeFile, "utf8").replace("[LEDGER] Facts", "[LEDGER] Facts edited by hand"));
  const reopened = createStore({ kind: "files", dir: home });
  check((await reopened.listNodes({ labels: ["ledger"] })).nodes[0].title.includes("edited by hand"), "a hand edit is reindexed on open");

  // One writer at a time: a live lock refuses a second writer.
  fs.writeFileSync(path.join(home, ".lock"), String(process.pid));
  let locked = false;
  try {
    await reopened.appendNote("2", "**F3** blocked");
  } catch (error) {
    locked = error instanceof StoreError;
  }
  check(locked, "a live lock refuses a second writer");
  fs.rmSync(path.join(home, ".lock"));
  reopened.close();

  fs.rmSync(base, { recursive: true, force: true });
  console.log("study-store self-test passed: files adapter satisfies the contract and its index");
}

// ---------------------------------------------------------------- command line

// import.meta.main, not a path comparison: new URL(import.meta.url).pathname is /C:/... on Windows, so the comparison never held there.
const isMain = import.meta.main;
if (isMain) {
  const args = process.argv.slice(2);
  const fail = (error: Error) => {
    console.error(error.message);
    process.exit(1);
  };
  if (args.includes("--self-test")) {
    selfTest().catch(fail);
  } else if (args[0] === "--init") {
    const dir = initFilesStore(args[1] ?? defaultStoreDir());
    console.log(`initialised ${dir}`);
  } else if (args[0] === "--seed" && args[1] && args[2]) {
    seedStore(args[1], JSON.parse(fs.readFileSync(args[2], "utf8"))).then(() => console.log(`seeded ${path.resolve(args[1])}`)).catch(fail);
  } else {
    console.error("usage: study-store.ts --self-test | --init <dir> | --seed <dir> <seed.json>");
    process.exit(2);
  }
}
