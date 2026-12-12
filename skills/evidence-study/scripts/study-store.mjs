#!/usr/bin/env node
/**
 * The study store: the tooling-neutral surface that evidence-study's tools read and write through.
 *
 * The concepts and operations are defined in references/store-contract.md. This file is the contract in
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
 * Self-test:  node study-store.mjs --self-test
 * Create:     node study-store.mjs --init <dir>
 * Fixture:    node study-store.mjs --seed <dir> <seed.json>
 */

import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import readline from "node:readline/promises";
import { DatabaseSync } from "node:sqlite";

export class StoreError extends Error {}

export function createStore(options) {
  if (options.kind === "itsaplan") return itsaplanStore(options);
  if (options.kind === "files") {
    if (!filesStoreInitialised(options.dir)) {
      throw new StoreError(`no study store at ${path.resolve(options.dir ?? "")}; create it with --init, or use openStore`);
    }
    return filesStore(options);
  }
  throw new StoreError(`unknown store kind "${options.kind}"; expected itsaplan or files`);
}

/** The tools' entry point. A files store that does not exist yet is created here or elsewhere, on the user's word. */
export async function openStore(options, { ask = askLocation } = {}) {
  if (options.kind !== "files") return createStore(options);
  if (!options.dir) throw new StoreError("the files store needs a folder");
  let dir = path.resolve(options.dir);
  if (!filesStoreInitialised(dir)) {
    if (options.create) {
      initFilesStore(dir);
    } else if (process.stdin.isTTY) {
      dir = path.resolve(await ask(dir));
      if (!filesStoreInitialised(dir)) initFilesStore(dir);
    } else {
      throw new StoreError(
        `no study store at ${dir}. Pass --create-store to create it there, or --store-dir to point at an existing one.`,
      );
    }
  }
  return createStore({ ...options, dir });
}

/** Asks where the study store goes. Returns the folder to use. */
export async function askLocation(dir) {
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

const asList = (body) => (Array.isArray(body) ? body : (body?.items ?? body?.results ?? []));
const idOf = (value) => (value === null || value === undefined ? null : String(value));

// ---------------------------------------------------------------- itsaplan

function itsaplanStore({ base, scope, key, fetchImpl = fetch }) {
  if (!scope) throw new StoreError("the itsaplan store needs a scope: the project key");
  if (!key) throw new StoreError("the itsaplan store needs an API key");
  // Accept the origin with or without the /api suffix; the routes below are added under /api.
  const origin = String(base ?? "https://itsaplan.cikang.dev").replace(/\/+$/, "").replace(/\/api$/, "");

  const rest = async (route) => {
    const response = await fetchImpl(`${origin}/api${route}`, { headers: { "x-api-key": key } });
    if (!response.ok) {
      throw new StoreError(`GET ${route} -> ${response.status} ${await response.text()}`);
    }
    return response.json();
  };

  let rpcId = 1;
  const mcp = async (name, args) => {
    const response = await fetchImpl(`${origin}/api/mcp`, {
      method: "POST",
      headers: {
        "x-api-key": key,
        "Content-Type": "application/json",
        Accept: "application/json, text/event-stream",
      },
      body: JSON.stringify({ jsonrpc: "2.0", id: rpcId++, method: "tools/call", params: { name, arguments: args } }),
    });
    const raw = await response.text();
    const line = raw.split("\n").map((l) => l.replace(/^data: /, "")).filter((l) => l.startsWith("{")).pop();
    if (!line) throw new StoreError(`${name}: no JSON in response (${response.status})`);
    const envelope = JSON.parse(line);
    if (envelope.error) throw new StoreError(`${name}: ${JSON.stringify(envelope.error).slice(0, 300)}`);
    const result = envelope.result;
    const text = (result?.content ?? []).map((c) => c.text ?? "").join("\n");
    if (result?.isError) throw new StoreError(`${name}: ${text.slice(0, 300)}`);
    try {
      return JSON.parse(text);
    } catch {
      return { raw: text };
    }
  };

  return {
    kind: "itsaplan",
    describe: () => `itsaplan project ${scope}`,

    /** The project's issues, flat. `complete` is false when the list endpoint returned a cursor. */
    async listNodes() {
      const body = await rest(`/projects/${scope}/issues?limit=500`);
      return {
        nodes: asList(body).map((row) => ({ id: idOf(row.id), identifier: row.identifier ?? null, title: row.title ?? "", parent: idOf(row.parentId) })),
        complete: Array.isArray(body) || !body.nextCursor,
      };
    },

    async readNode(id) {
      const row = await rest(`/issues/${id}`);
      return { id: idOf(row.id), title: row.title ?? "", parent: idOf(row.parentId), body: String(row.description ?? "") };
    },

    /**
     * Notes on a node, oldest-first is not guaranteed; callers match by id. The feed is paged and
     * its cursor is re-sent unchanged when it does not advance, so paging stops on a repeat and
     * reports `complete: false` rather than looping.
     */
    async listNotes(nodeId) {
      const seen = new Set();
      const rows = [];
      let cursor = null;
      let complete = false;
      for (let page = 0; page < 40; page += 1) {
        const query = cursor ? `?limit=500&cursor=${encodeURIComponent(JSON.stringify(cursor))}` : "?limit=500";
        const body = await rest(`/issues/${nodeId}/feed${query}`);
        const batch = asList(body);
        let fresh = 0;
        for (const row of batch) {
          const rowKey = String(row.id);
          if (seen.has(rowKey)) continue;
          seen.add(rowKey);
          fresh += 1;
          rows.push(row);
        }
        const next = Array.isArray(body) ? null : (body.nextCursor ?? null);
        if (!next) {
          complete = true;
          break;
        }
        if (batch.length === 0 || fresh === 0 || JSON.stringify(next) === JSON.stringify(cursor)) break;
        cursor = next;
      }
      const notes = rows
        .filter((row) => (row.kind ?? "comment") === "comment")
        .map((row) => ({
          id: String(row.id),
          body: String(row.body ?? row.comment_html ?? ""),
          replyTo: idOf(row.replyToId),
          createdAt: row.createdAt ?? null,
        }));
      return { notes, complete };
    },

    async appendNote(nodeId, body, { replyTo = null } = {}) {
      const args = { issueId: Number(nodeId), body };
      if (replyTo !== null) args.replyToId = Number(replyTo);
      const result = await mcp("add_comment", args);
      return { id: idOf(result?.id) };
    },

    async listDocuments() {
      const body = await rest(`/projects/${scope}/documents`);
      return {
        documents: asList(body).map((row) => ({ id: idOf(row.id), title: row.title ?? "", parent: idOf(row.parentId) })),
        complete: Array.isArray(body) || !body.nextCursor,
      };
    },

    async readDocument(id) {
      const row = await rest(`/projects/${scope}/documents/${id}`);
      return {
        id: idOf(row.id),
        title: row.title ?? "",
        parent: idOf(row.parentId),
        text: String(row.content ?? ""),
        version: row.version,
      };
    },

    /** Compare-and-set through the server's update_document; the server refuses a stale version. */
    async writeDocument(id, text, version) {
      const result = await mcp("update_document", { projectKey: scope, documentId: Number(id), version, content: text });
      return { version: result?.version };
    },
  };
}

// ---------------------------------------------------------------- files

/**
 * Layout under <dir>:
 *   study-store.json           the folder marker: { format, created }
 *   nodes/<id>.md              frontmatter: id, title, parent, labels; body = the node's body
 *   notes/<nodeId>/<id>.md     frontmatter: id, nodeId, seq, replyTo, createdAt; body = the note's body
 *   documents/<id>.md          frontmatter: id, title, parent, version; body = the document's text
 *   index.sqlite               derived: FTS5 over the bodies, plus entries and labels. Rebuilt from the files.
 *   .lock                      the pid of the one writer, while a write is in progress
 * Frontmatter is one `key: <JSON>` per line, so a colon or a quote in a value is safe.
 *
 * The Markdown files are the source of truth. A single item is read from its file. Listings and searches
 * come from the index, which is checked against the files every time the store is opened, so a file
 * edited by hand is picked up.
 */
const MARKER = "study-store.json";
const FORMAT = "study-store/2";
const SAFE_ID = /^[A-Za-z0-9._-]+$/;

export function filesStoreInitialised(dir) {
  return dir !== undefined && fs.existsSync(path.join(path.resolve(dir), MARKER));
}

export function initFilesStore(dir) {
  const root = path.resolve(dir);
  for (const d of [root, path.join(root, "nodes"), path.join(root, "documents"), path.join(root, "notes")]) {
    fs.mkdirSync(d, { recursive: true });
  }
  const marker = path.join(root, MARKER);
  if (!fs.existsSync(marker)) {
    fs.writeFileSync(marker, `${JSON.stringify({ format: FORMAT, created: new Date().toISOString() }, null, 2)}\n`, "utf8");
  }
  return root;
}

function parseFront(text) {
  const m = text.match(/^---\n([\s\S]*?)\n---\n([\s\S]*)$/);
  if (!m) throw new StoreError("file has no frontmatter");
  const meta = {};
  for (const line of m[1].split("\n")) {
    const i = line.indexOf(": ");
    if (i > 0) meta[line.slice(0, i)] = JSON.parse(line.slice(i + 2));
  }
  let body = m[2];
  if (body.endsWith("\n")) body = body.slice(0, -1);
  return { meta, body };
}

function renderFront(meta, body) {
  const head = Object.entries(meta).map(([k, v]) => `${k}: ${JSON.stringify(v)}`).join("\n");
  return `---\n${head}\n---\n${body}\n`;
}

const hashOf = (text) => crypto.createHash("sha256").update(text).digest("hex");
const mdFiles = (dir) => (fs.existsSync(dir) ? fs.readdirSync(dir).filter((f) => f.endsWith(".md")).sort() : []);

function filesStore({ dir }) {
  const root = path.resolve(dir);
  const nodesDir = path.join(root, "nodes");
  const docsDir = path.join(root, "documents");
  const notesDir = path.join(root, "notes");
  const lockPath = path.join(root, ".lock");
  const db = new DatabaseSync(path.join(root, "index.sqlite"));
  db.exec(`
    CREATE TABLE IF NOT EXISTS entries (kind TEXT, id TEXT, parent TEXT, title TEXT, version INTEGER, hash TEXT, PRIMARY KEY (kind, id));
    CREATE TABLE IF NOT EXISTS labels (kind TEXT, id TEXT, label TEXT, PRIMARY KEY (kind, id, label));
    CREATE VIRTUAL TABLE IF NOT EXISTS fts USING fts5(kind UNINDEXED, id UNINDEXED, body);
  `);

  const safe = (id) => {
    const s = String(id);
    if (!SAFE_ID.test(s)) throw new StoreError(`id "${s}" cannot be a file name (letters, digits, dot, dash, underscore)`);
    return s;
  };
  const fileFor = {
    node: (id) => path.join(nodesDir, `${safe(id)}.md`),
    document: (id) => path.join(docsDir, `${safe(id)}.md`),
    note: (nodeId, id) => path.join(notesDir, safe(nodeId), `${safe(id)}.md`),
  };

  // ---- index: derived from the files

  /** Index fields of one file. A note's key is `<nodeId>/<noteId>`. */
  function describe(kind, text) {
    const { meta, body } = parseFront(text);
    if (kind === "note") return { key: `${meta.nodeId}/${meta.id}`, parent: String(meta.nodeId), title: null, version: null, labels: [], fts: body };
    return {
      key: String(meta.id),
      parent: meta.parent ?? null,
      title: meta.title ?? "",
      version: kind === "document" ? Number(meta.version) : null,
      labels: kind === "node" ? (meta.labels ?? []) : [],
      fts: `${meta.title ?? ""}\n${body}`,
    };
  }

  function removeRows(kind, key) {
    db.prepare("DELETE FROM entries WHERE kind = ? AND id = ?").run(kind, key);
    db.prepare("DELETE FROM labels WHERE kind = ? AND id = ?").run(kind, key);
    db.prepare("DELETE FROM fts WHERE kind = ? AND id = ?").run(kind, key);
  }

  function indexText(kind, text, hash) {
    const d = describe(kind, text);
    removeRows(kind, d.key);
    db.prepare("INSERT INTO entries (kind, id, parent, title, version, hash) VALUES (?, ?, ?, ?, ?, ?)").run(kind, d.key, d.parent, d.title, d.version, hash);
    for (const label of d.labels) db.prepare("INSERT INTO labels (kind, id, label) VALUES (?, ?, ?)").run(kind, d.key, String(label));
    db.prepare("INSERT INTO fts (kind, id, body) VALUES (?, ?, ?)").run(kind, d.key, d.fts);
  }

  const indexFile = (kind, file) => {
    const text = fs.readFileSync(file, "utf8");
    indexText(kind, text, hashOf(text));
  };

  /** Brings the index in line with the files: reindexes changed files, drops rows for deleted ones. */
  function reconcile() {
    const seen = { node: new Set(), document: new Set(), note: new Set() };
    const files = [];
    for (const f of mdFiles(nodesDir)) files.push(["node", path.join(nodesDir, f)]);
    for (const f of mdFiles(docsDir)) files.push(["document", path.join(docsDir, f)]);
    if (fs.existsSync(notesDir)) {
      for (const d of fs.readdirSync(notesDir).sort()) {
        for (const f of mdFiles(path.join(notesDir, d))) files.push(["note", path.join(notesDir, d, f)]);
      }
    }
    for (const [kind, file] of files) {
      const text = fs.readFileSync(file, "utf8");
      let key;
      try {
        key = describe(kind, text).key;
      } catch (error) {
        throw new StoreError(`${file}: ${error.message}`);
      }
      seen[kind].add(key);
      const row = db.prepare("SELECT hash FROM entries WHERE kind = ? AND id = ?").get(kind, key);
      if (!row || row.hash !== hashOf(text)) indexText(kind, text, hashOf(text));
    }
    for (const kind of Object.keys(seen)) {
      for (const row of db.prepare("SELECT id FROM entries WHERE kind = ?").all(kind)) {
        if (!seen[kind].has(row.id)) removeRows(kind, row.id);
      }
    }
  }

  /** Lists rows from the index, filtered by parent and by labels (all must match). */
  function listRows(kind, { parent, labels = [] } = {}) {
    let sql = "SELECT id, parent, title FROM entries WHERE kind = ?";
    const args = [kind];
    if (parent !== undefined) {
      sql += " AND parent IS ?";
      args.push(parent === null ? null : String(parent));
    }
    for (const label of labels) {
      sql += " AND id IN (SELECT id FROM labels WHERE kind = ? AND label = ?)";
      args.push(kind, String(label));
    }
    sql += " ORDER BY id";
    return db.prepare(sql).all(...args).map((r) => ({
      id: r.id,
      parent: r.parent,
      title: r.title,
      labels: db.prepare("SELECT label FROM labels WHERE kind = ? AND id = ? ORDER BY label").all(kind, r.id).map((x) => x.label),
    }));
  }

  /** Full-text search. Every word must match; when no item has every word, items with some words are returned and flagged. */
  function search(kind, text, nodeId) {
    const words = String(text ?? "").trim().split(/\s+/).filter(Boolean).map((w) => `"${w.replace(/"/g, '""')}"`);
    if (words.length === 0) return { ids: [], partial: false };
    const scope = nodeId === undefined ? "" : " AND id LIKE ?";
    const extra = nodeId === undefined ? [] : [`${safe(nodeId)}/%`];
    const run = (joiner) =>
      db.prepare(`SELECT id FROM fts WHERE kind = ? AND fts MATCH ?${scope} ORDER BY id`).all(kind, words.join(joiner), ...extra).map((r) => r.id);
    const exact = run(" AND ");
    if (exact.length > 0 || words.length === 1) return { ids: exact, partial: false };
    return { ids: run(" OR "), partial: true };
  }

  // ---- the files

  function notesOf(nodeId) {
    const dir = path.join(notesDir, safe(nodeId));
    return mdFiles(dir)
      .map((f) => {
        const { meta, body } = parseFront(fs.readFileSync(path.join(dir, f), "utf8"));
        return { seq: Number(meta.seq), id: String(meta.id), body, replyTo: meta.replyTo ?? null, createdAt: meta.createdAt };
      })
      .sort((a, b) => a.seq - b.seq);
  }

  // Writes take the lock. Two writers cannot both hold it; a lock left by a dead process is taken over.
  const alive = (pid) => {
    try {
      process.kill(pid, 0);
      return true;
    } catch (error) {
      return error.code === "EPERM";
    }
  };
  function locked(fn) {
    let fd;
    try {
      fd = fs.openSync(lockPath, "wx");
    } catch (error) {
      if (error.code !== "EEXIST") throw error;
      const pid = Number(fs.readFileSync(lockPath, "utf8").trim());
      if (pid && alive(pid)) throw new StoreError(`another writer (pid ${pid}) holds ${root}`);
      fs.rmSync(lockPath, { force: true });
      fd = fs.openSync(lockPath, "wx");
    }
    fs.writeSync(fd, String(process.pid));
    fs.closeSync(fd);
    try {
      return fn();
    } finally {
      fs.rmSync(lockPath, { force: true });
    }
  }

  function writeFile(file, text, { exclusive = false } = {}) {
    fs.mkdirSync(path.dirname(file), { recursive: true });
    if (exclusive) {
      fs.writeFileSync(file, text, { encoding: "utf8", flag: "wx" });
      return;
    }
    const tmp = `${file}.tmp`;
    fs.writeFileSync(tmp, text, "utf8");
    fs.renameSync(tmp, file);
  }

  reconcile();

  return {
    kind: "files",
    root,
    describe: () => `files store ${root} (Markdown bodies, SQLite FTS5 index)`,

    async listNodes(filter = {}) {
      return { nodes: listRows("node", filter).map((r) => ({ id: r.id, identifier: null, title: r.title ?? "", parent: idOf(r.parent), labels: r.labels })), complete: true };
    },

    async readNode(id) {
      const file = fileFor.node(id);
      if (!fs.existsSync(file)) throw new StoreError(`node ${id} not found in ${root}`);
      const { meta, body } = parseFront(fs.readFileSync(file, "utf8"));
      return { id: String(meta.id), title: meta.title ?? "", parent: idOf(meta.parent), body };
    },

    async listNotes(nodeId) {
      return { notes: notesOf(nodeId).map(({ seq, ...n }) => n), complete: true };
    },

    async appendNote(nodeId, body, { replyTo = null } = {}) {
      return locked(() => {
        const seq = (notesOf(nodeId).at(-1)?.seq ?? 0) + 1;
        const id = `${safe(nodeId)}-${seq}`;
        const file = fileFor.note(nodeId, id);
        writeFile(file, renderFront({ id, nodeId: String(nodeId), seq, replyTo: idOf(replyTo), createdAt: new Date().toISOString() }, String(body)), { exclusive: true });
        indexFile("note", file);
        return { id };
      });
    },

    async listDocuments(filter = {}) {
      return { documents: listRows("document", filter).map((r) => ({ id: r.id, title: r.title ?? "", parent: idOf(r.parent) })), complete: true };
    },

    async readDocument(id) {
      const file = fileFor.document(id);
      if (!fs.existsSync(file)) throw new StoreError(`document ${id} not found in ${root}`);
      const { meta, body } = parseFront(fs.readFileSync(file, "utf8"));
      return { id: String(meta.id), title: meta.title ?? "", parent: idOf(meta.parent), text: body, version: Number(meta.version) };
    },

    async writeDocument(id, text, version) {
      return locked(() => {
        const file = fileFor.document(id);
        if (!fs.existsSync(file)) throw new StoreError(`document ${id} not found in ${root}`);
        const { meta } = parseFront(fs.readFileSync(file, "utf8"));
        if (Number(version) !== Number(meta.version)) {
          throw new StoreError(`stale write to ${id}: expected version ${version}, store has ${meta.version}`);
        }
        const next = { ...meta, version: Number(meta.version) + 1 };
        writeFile(file, renderFront(next, String(text)));
        indexFile("document", file);
        return { version: next.version };
      });
    },

    // ---- searches (D1): the index answers, the files are the source

    async searchNodes(text) {
      return { ...search("node", text), complete: true };
    },

    async searchNotes(text, { nodeId } = {}) {
      const r = search("note", text, nodeId);
      return { notes: r.ids.map((key) => { const [n, i] = key.split("/"); return { nodeId: n, id: i }; }), partial: r.partial, complete: true };
    },

    async searchDocuments(text) {
      return { ...search("document", text), complete: true };
    },

    // ---- outside the contract (section 5): the store's own tools create nodes, documents and notes

    async createNode({ id, title = "", parent = null, labels = [], body = "" }) {
      return locked(() => {
        const file = fileFor.node(id);
        writeFile(file, renderFront({ id: String(id), title, parent: idOf(parent), labels: labels.map(String) }, String(body)), { exclusive: true });
        indexFile("node", file);
        return { id: String(id) };
      });
    },

    async createDocument({ id, title = "", parent = null, text = "", version = 1 }) {
      return locked(() => {
        const file = fileFor.document(id);
        writeFile(file, renderFront({ id: String(id), title, parent: idOf(parent), version: Number(version) }, String(text)), { exclusive: true });
        indexFile("document", file);
        return { id: String(id) };
      });
    },

    async importNote(nodeId, id, body, replyTo = null) {
      return locked(() => {
        const seq = Number(String(id).split("-").pop());
        const file = fileFor.note(nodeId, id);
        writeFile(file, renderFront({ id: String(id), nodeId: String(nodeId), seq, replyTo: idOf(replyTo), createdAt: new Date().toISOString() }, String(body)), { exclusive: true });
        indexFile("note", file);
        return { id: String(id) };
      });
    },

    close() {
      db.close();
    },
  };
}

/** Fixture and first-run helper: creates the store in <dir> and writes the seed's nodes, documents and notes. */
export async function seedStore(dir, seed) {
  const store = await openStore({ kind: "files", dir, create: true });
  try {
    for (const n of seed.nodes ?? []) await store.createNode(n);
    for (const d of seed.documents ?? []) await store.createDocument(d);
    for (const n of seed.notes ?? []) await store.importNote(n.nodeId, n.id, n.body, n.replyTo ?? null);
  } finally {
    store.close();
  }
}

// ---------------------------------------------------------------- self-test

async function selfTest() {
  const base = fs.mkdtempSync(path.join(os.tmpdir(), "study-store-"));
  const home = path.join(base, "study");
  const check = (condition, message) => {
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

  check((await store.listNotes("2")).notes.length === 0, "an empty ledger lists no notes");
  const one = await store.appendNote("2", "**F1** first fact");
  await store.appendNote("2", "**F2** second fact", { replyTo: one.id });
  const ledger = await store.listNotes("2");
  check(ledger.notes.length === 2 && ledger.notes[1].replyTo === one.id, "appended notes keep order and replyTo");

  const hit = await store.searchNotes("second fact");
  check(hit.partial === false && hit.notes.length === 1 && hit.notes[0].id === ledger.notes[1].id, "search finds a note that has every word");
  const partial = await store.searchNotes("second banana");
  check(partial.partial === true && partial.notes.length === 1, "a partial match is returned and flagged");

  await store.createDocument({ id: "5", title: "Study map", text: "map v1" });
  const doc = await store.readDocument("5");
  check(doc.text === "map v1" && doc.version === 1, "readDocument returns text and version");
  check((await store.searchDocuments("map")).ids.join() === "5", "search finds a document");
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

const isMain = process.argv[1] && path.resolve(process.argv[1]) === path.resolve(new URL(import.meta.url).pathname);
if (isMain) {
  const args = process.argv.slice(2);
  const fail = (error) => {
    console.error(error.message);
    process.exit(1);
  };
  if (args.includes("--self-test")) {
    selfTest().catch(fail);
  } else if (args[0] === "--init" && args[1]) {
    initFilesStore(args[1]);
    console.log(`initialised ${path.resolve(args[1])}`);
  } else if (args[0] === "--seed" && args[1] && args[2]) {
    seedStore(args[1], JSON.parse(fs.readFileSync(args[2], "utf8"))).then(() => console.log(`seeded ${path.resolve(args[1])}`)).catch(fail);
  } else {
    console.error("usage: study-store.mjs --self-test | --init <dir> | --seed <dir> <seed.json>");
    process.exit(2);
  }
}
