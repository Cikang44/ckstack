#!/usr/bin/env node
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
 * Self-test:  node study-store.js --self-test
 * Create:     node study-store.js --init <dir>
 * Fixture:    node study-store.js --seed <dir> <seed.json>
 */

import crypto from "node:crypto";
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import readline from "node:readline/promises";
import { DatabaseSync } from "node:sqlite";

export class StoreError extends Error {}

/** The default folder of a file store: `.ckstack/` at the git root, or in the working directory outside git. */
export function defaultStoreDir(cwd = process.cwd()) {
  let root = cwd;
  try {
    root = execFileSync("git", ["-C", cwd, "rev-parse", "--show-toplevel"], { stdio: ["ignore", "pipe", "ignore"] }).toString().trim() || cwd;
  } catch {
    root = cwd;
  }
  return path.join(root, ".ckstack");
}

export function createStore(options) {
  if (options.kind === "itsaplan") return itsaplanStore(options);
  if (options.kind === "files") {
    const dir = options.dir ?? defaultStoreDir();
    if (!filesStoreInitialised(dir)) {
      throw new StoreError(`no study store at ${path.resolve(dir)}; create it with --init, or use openStore`);
    }
    return filesStore({ ...options, dir });
  }
  throw new StoreError(`unknown store kind "${options.kind}"; expected itsaplan or files`);
}

/** The tools' entry point. A files store that does not exist yet is created here or elsewhere, on the user's word. */
export async function openStore(options, { ask = askLocation } = {}) {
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

/**
 * The itsaplan adapter. It is the reference for the contract's semantics: the files adapter is checked
 * against it (scripts/test-parity.js). Searches use the server's own search, and the adapter checks each
 * hit's text, so `partial` is decided by the same rule the files adapter uses.
 */
function itsaplanStore({ base, scope, key, fetchImpl = fetch }) {
  if (!scope) throw new StoreError("the itsaplan store needs a scope: the project key");
  if (!key) throw new StoreError("the itsaplan store needs an API key");
  // Accept the origin with or without the /api suffix; the routes below are added under /api.
  const origin = String(base ?? "https://itsaplan.cikang.dev").replace(/\/+$/, "").replace(/\/api$/, "");

  const rest = async (route, attempt = 0) => {
    const response = await fetchImpl(`${origin}/api${route}`, { headers: { "x-api-key": key } });
    if (!response.ok) {
      const body = await response.text();
      // Rate limited by key: wait as the server says, then retry.
      const wait = /Try again in (\d+)\s*s/.exec(body);
      if (response.status === 429 && wait && attempt < 8) {
        await new Promise((resolve) => setTimeout(resolve, (Number(wait[1]) + 1) * 1000));
        return rest(route, attempt + 1);
      }
      throw new StoreError(`GET ${route} -> ${response.status} ${body}`);
    }
    return response.json();
  };

  let rpcId = 1;
  const pause = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
  const mcp = async (name, args, attempt = 0) => {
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
    const result = envelope.result;
    const text = (result?.content ?? []).map((c) => c.text ?? "").join("\n");
    const failure = envelope.error ? JSON.stringify(envelope.error) : result?.isError ? text : null;
    if (failure) {
      // The server rate-limits by key and says how long to wait. Wait, then retry; give up after a few tries.
      const wait = /Try again in (\d+)\s*s/.exec(failure);
      if (wait && attempt < 8) {
        await pause((Number(wait[1]) + 1) * 1000);
        return mcp(name, args, attempt + 1);
      }
      throw new StoreError(`${name}: ${failure.slice(0, 300)}`);
    }
    try {
      return JSON.parse(text);
    } catch {
      return { raw: text };
    }
  };

  // Labels are names in the contract and ids in itsaplan. The project's label list is read once per store.
  let labelMaps = null;
  const labelsOf = async () => {
    if (!labelMaps) {
      const project = await mcp("get_project", { projectKey: scope });
      const list = project.labels ?? [];
      labelMaps = {
        byName: new Map(list.map((l) => [l.name, String(l.id)])),
        byId: new Map(list.map((l) => [String(l.id), l.name])),
      };
    }
    return labelMaps;
  };

  const toNode = (row, labels) => ({
    id: String(row.id),
    identifier: row.identifier ?? null,
    title: row.title ?? "",
    parent: idOf(row.parentId),
    labels: (row.labelIds ?? []).map((id) => labels.byId.get(String(id))).filter(Boolean).sort(),
  });

  /** One page of issues for list_issues: at most 500, so `complete` is false at the cap. */
  const LIMIT = 500;
  async function listIssueRows(filter) {
    const labels = await labelsOf();
    const labelIds = [];
    for (const name of filter.labels ?? []) {
      const id = labels.byName.get(name);
      if (!id) return null; // a label the project does not have matches nothing
      labelIds.push(id);
    }
    const args = { projectKey: scope, limit: LIMIT };
    if (filter.includeArchived) args.includeArchived = "true";
    if (filter.parent !== undefined && filter.parent !== null) args.parentId = Number(filter.parent);
    if (labelIds.length) args.labelIds = labelIds.join(",");
    let rows = asList(await mcp("list_issues", args));
    if (filter.parent !== undefined) rows = rows.filter((r) => idOf(r.parentId) === idOf(filter.parent));
    return { rows, labels, complete: rows.length < LIMIT };
  }

  /** Every note on a node, through the feed (the same reader as listNotes). Paged; `complete` is false if the cursor stops. */
  async function feedNotes(nodeId) {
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
  }

  /** Every comment on an issue, replies included, following the cursor. */
  async function allComments(issueId) {
    const out = [];
    const seen = new Set();
    let cursor;
    for (let page = 0; page < 200; page += 1) {
      const before = out.length;
      const r = await mcp("list_issue_activity", { issueId: Number(issueId), filter: "comments", limit: 100, ...(cursor ? { cursor } : {}) });
      const add = (row, replyTo) => {
        const id = String(row.id);
        if (seen.has(id)) return;
        seen.add(id);
        out.push({ id, body: row.body ?? "", replyTo });
      };
      for (const it of r.items ?? []) {
        add(it, it.replyToId == null ? null : String(it.replyToId));
        for (const rep of it.replies ?? []) add(rep, String(it.id));
      }
      if (!r.nextCursor) return { notes: out, complete: true };
      // The server's cursor can stop advancing; the rest of the comments cannot be read, so the read is incomplete.
      if (out.length === before) return { notes: out, complete: false };
      cursor = r.nextCursor;
    }
    return { notes: out, complete: false };
  }

  /** An item's searchable text, as the files adapter builds it. */
  async function textOf(kind, id) {
    if (kind === "node") {
      const issue = await mcp("get_issue", { issueId: Number(id) });
      const comments = await feedNotes(id);
      const text = [issue.identifier ?? "", issue.title ?? "", issue.description ?? "", ...comments.notes.map((c) => c.body)].join("\n");
      return { text, complete: comments.complete };
    }
    const doc = await rest(`/projects/${scope}/documents/${id}`);
    return { text: `${doc.title ?? ""}\n${doc.content ?? ""}`, complete: true };
  }

  const wordsOf = (text) => String(text ?? "").trim().split(/\s+/).filter(Boolean);
  const hasAll = (text, ws) => ws.every((w) => text.toLowerCase().includes(w.toLowerCase()));

  const rowsOf = (r) => (Array.isArray(r) ? r : (r.issues ?? r.items ?? r.results ?? r.documents ?? []));

  /** Runs fn over items, at most n at a time. Keeps the order of the results. */
  async function mapLimit(items, n, fn) {
    const out = new Array(items.length);
    let i = 0;
    await Promise.all(Array.from({ length: Math.min(n, items.length) }, async () => {
      while (i < items.length) {
        const k = i;
        i += 1;
        out[k] = await fn(items[k]);
      }
    }));
    return out;
  }

  /**
   * The contract's rule, applied to the candidates the server returns. The server's search is a superset:
   * it also returns some items for text that is in their subtasks or labels (probed in the parity test), so the
   * rule is applied to each item's own text here. If some items hold every word, those are the result with
   * `partial: false`. If none does, the items that hold some word are returned with `partial: true`.
   * `complete` is false when an item's text could not be read in full.
   */
  async function searchItems(kind, text, candidates) {
    const ws = wordsOf(text);
    if (ws.length === 0) return { ids: [], partial: false, complete: true };
    const reads = await mapLimit(candidates, 4, async (id) => ({ id, ...(await textOf(kind, id)) }));
    const complete = reads.every((r) => r.complete);
    const all = reads.filter((r) => hasAll(r.text, ws)).map((r) => r.id);
    if (all.length > 0) return { ids: all.sort(), partial: false, complete };
    const some = reads.filter((r) => ws.some((w) => r.text.toLowerCase().includes(w.toLowerCase()))).map((r) => r.id);
    return { ids: some.sort(), partial: true, complete };
  }

  return {
    kind: "itsaplan",
    describe: () => `itsaplan project ${scope}`,

    async listNodes(filter = {}) {
      const r = await listIssueRows(filter);
      if (r === null) return { nodes: [], complete: true };
      return { nodes: r.rows.map((row) => toNode(row, r.labels)), complete: r.complete };
    },

    async readNode(id) {
      const row = await rest(`/issues/${id}`);
      return { id: idOf(row.id), title: row.title ?? "", parent: idOf(row.parentId), body: String(row.description ?? "") };
    },

    /** Notes on a node: the feed, paged (see feedNotes). */
    async listNotes(nodeId) {
      return feedNotes(nodeId);
    },

    async appendNote(nodeId, body, { replyTo = null } = {}) {
      const args = { issueId: Number(nodeId), body };
      if (replyTo !== null) args.replyToId = Number(replyTo);
      const result = await mcp("add_comment", args);
      return { id: idOf(result?.id) };
    },

    async listDocuments(filter = {}) {
      const body = await rest(`/projects/${scope}/documents`);
      let documents = asList(body).map((row) => ({ id: idOf(row.id), title: row.title ?? "", parent: idOf(row.parentId) }));
      if (filter.parent !== undefined) documents = documents.filter((d) => d.parent === idOf(filter.parent));
      return { documents, complete: Array.isArray(body) || !body.nextCursor };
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

    // ---- searches: the server finds candidates; the adapter checks each candidate's text (the files adapter's rule)

    async searchNodes(text) {
      const ws = wordsOf(text);
      if (ws.length === 0) return { ids: [], partial: false, complete: true };
      const found = rowsOf(await mcp("search_issues", { projectKey: scope, q: text, limit: LIMIT, view: "compact" }));
      const r = await searchItems("node", text, found.map((x) => String(x.id)));
      return { ids: r.ids, partial: r.partial, complete: found.length < LIMIT && r.complete };
    },

    async searchNotes(text, { nodeId } = {}) {
      const ws = wordsOf(text);
      if (ws.length === 0) return { notes: [], partial: false, complete: true };
      let candidates;
      let complete = true;
      if (nodeId !== undefined) {
        candidates = [String(nodeId)];
      } else {
        const found = rowsOf(await mcp("search_issues", { projectKey: scope, q: text, limit: LIMIT, view: "compact" }));
        candidates = found.map((x) => String(x.id));
        complete = found.length < LIMIT;
      }
      const perNode = await mapLimit(candidates, 8, async (id) => {
        const listed = await this.listNotes(id);
        return { complete: listed.complete, notes: listed.notes.map((n) => ({ nodeId: id, id: n.id, body: n.body })) };
      });
      complete = complete && perNode.every((p) => p.complete);
      const notes = perNode.flatMap((p) => p.notes).filter((n) => hasAll(n.body, ws)).map(({ nodeId: nid, id }) => ({ nodeId: nid, id }));
      return { notes, partial: false, complete };
    },

    /** Document search is the server's phrase search: the whole query, trimmed, as one substring. No word split, no fallback. */
    async searchDocuments(text) {
      const phrase = String(text ?? "").trim();
      if (phrase === "") return { ids: [], partial: false, complete: true };
      // The server also matches documents through their linked issues; the phrase is checked against the document's own text.
      const found = rowsOf(await mcp("list_documents", { projectKey: scope, q: phrase }));
      const reads = await mapLimit(found, 4, async (d) => ({ id: String(d.id), ...(await textOf("document", d.id)) }));
      const ids = reads.filter((r) => r.text.toLowerCase().includes(phrase.toLowerCase())).map((r) => r.id).sort();
      return { ids, partial: false, complete: found.length < LIMIT && reads.every((r) => r.complete) };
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
  // Trigram tokens give case-insensitive substring matching (the itsaplan search rule). Words shorter than
  // three characters cannot use a trigram, so they are matched with instr() over the same indexed text.
  // The index is derived from the files, so an index of another schema version is dropped and rebuilt.
  const SCHEMA = 3;
  if (db.prepare("PRAGMA user_version").get().user_version !== SCHEMA) {
    db.exec("DROP TABLE IF EXISTS fts; DROP TABLE IF EXISTS labels; DROP TABLE IF EXISTS entries;");
  }
  db.exec(`
    CREATE TABLE IF NOT EXISTS entries (kind TEXT, id TEXT, parent TEXT, title TEXT, version INTEGER, hash TEXT, archived INTEGER DEFAULT 0, PRIMARY KEY (kind, id));
    CREATE TABLE IF NOT EXISTS labels (kind TEXT, id TEXT, label TEXT, PRIMARY KEY (kind, id, label));
    CREATE VIRTUAL TABLE IF NOT EXISTS fts USING fts5(kind UNINDEXED, id UNINDEXED, body, tokenize = 'trigram');
    PRAGMA user_version = ${SCHEMA};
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

  // ---- the files, read for one item or one node's notes

  const nodeIdentifier = (id) => {
    const file = fileFor.node(id);
    return fs.existsSync(file) ? (parseFront(fs.readFileSync(file, "utf8")).meta.identifier ?? null) : null;
  };

  function notesOf(nodeId) {
    const dir = path.join(notesDir, safe(nodeId));
    return mdFiles(dir)
      .map((f) => {
        const { meta, body } = parseFront(fs.readFileSync(path.join(dir, f), "utf8"));
        return { seq: Number(meta.seq), id: String(meta.id), body, replyTo: meta.replyTo ?? null, createdAt: meta.createdAt };
      })
      .sort((a, b) => a.seq - b.seq);
  }

  /** A node's searchable text, as itsaplan's search sees an issue: identifier, title, body and comments. */
  function nodeText(nodeId, nodeFileText) {
    const { meta, body } = parseFront(nodeFileText);
    const comments = notesOf(nodeId).map((n) => n.body);
    return [meta.identifier ?? "", meta.title ?? "", body, ...comments].join("\n");
  }

  // ---- the index, derived from the files

  function removeRows(kind, key) {
    db.prepare("DELETE FROM entries WHERE kind = ? AND id = ?").run(kind, key);
    db.prepare("DELETE FROM labels WHERE kind = ? AND id = ?").run(kind, key);
    db.prepare("DELETE FROM fts WHERE kind = ? AND id = ?").run(kind, key);
  }

  function putRows(kind, key, { parent, title, version, hash, labels = [], text, archived = false }) {
    removeRows(kind, key);
    db.prepare("INSERT INTO entries (kind, id, parent, title, version, hash, archived) VALUES (?, ?, ?, ?, ?, ?, ?)").run(kind, key, parent, title, version, hash, archived ? 1 : 0);
    for (const label of labels) db.prepare("INSERT INTO labels (kind, id, label) VALUES (?, ?, ?)").run(kind, key, String(label));
    db.prepare("INSERT INTO fts (kind, id, body) VALUES (?, ?, ?)").run(kind, key, text);
  }

  function indexNode(nodeId) {
    const file = fileFor.node(nodeId);
    if (!fs.existsSync(file)) {
      removeRows("node", String(nodeId));
      return;
    }
    const text = fs.readFileSync(file, "utf8");
    const { meta } = parseFront(text);
    const full = nodeText(nodeId, text);
    putRows("node", String(nodeId), { parent: idOf(meta.parent), title: meta.title ?? "", version: null, hash: hashOf(full), labels: meta.labels ?? [], text: full, archived: meta.archived === true });
  }

  function indexNote(nodeId, noteId, file) {
    const text = fs.readFileSync(file, "utf8");
    const { body } = parseFront(text);
    putRows("note", `${nodeId}/${noteId}`, { parent: String(nodeId), title: null, version: null, hash: hashOf(text), text: body });
  }

  function indexDocument(id) {
    const file = fileFor.document(id);
    const text = fs.readFileSync(file, "utf8");
    const { meta, body } = parseFront(text);
    putRows("document", String(meta.id), { parent: idOf(meta.parent), title: meta.title ?? "", version: Number(meta.version), hash: hashOf(text), text: `${meta.title ?? ""}\n${body}` });
  }

  /** Brings the index in line with the files: reindexes what changed and drops rows whose files are gone. */
  function reconcile() {
    const seen = { node: new Set(), document: new Set(), note: new Set() };
    const row = (kind, key) => db.prepare("SELECT hash FROM entries WHERE kind = ? AND id = ?").get(kind, key);
    for (const f of mdFiles(nodesDir)) {
      const nodeId = f.slice(0, -3);
      seen.node.add(nodeId);
      const text = fs.readFileSync(path.join(nodesDir, f), "utf8");
      const full = nodeText(nodeId, text);
      if (!row("node", nodeId) || row("node", nodeId).hash !== hashOf(full)) indexNode(nodeId);
    }
    for (const f of mdFiles(docsDir)) {
      const id = f.slice(0, -3);
      seen.document.add(id);
      const text = fs.readFileSync(path.join(docsDir, f), "utf8");
      if (!row("document", id) || row("document", id).hash !== hashOf(text)) indexDocument(id);
    }
    if (fs.existsSync(notesDir)) {
      for (const d of fs.readdirSync(notesDir).sort()) {
        for (const f of mdFiles(path.join(notesDir, d))) {
          const key = `${d}/${f.slice(0, -3)}`;
          seen.note.add(key);
          const file = path.join(notesDir, d, f);
          const text = fs.readFileSync(file, "utf8");
          if (!row("note", key) || row("note", key).hash !== hashOf(text)) indexNote(d, f.slice(0, -3), file);
        }
      }
    }
    for (const kind of Object.keys(seen)) {
      for (const r of db.prepare("SELECT id FROM entries WHERE kind = ?").all(kind)) {
        if (!seen[kind].has(r.id)) removeRows(kind, r.id);
      }
    }
  }

  // ---- search: every word must match (substring, case-insensitive); with no full match, the items that
  // match some word are returned and flagged `partial`. Notes never fall back: they are matched whole.

  const words = (text) => String(text ?? "").trim().split(/\s+/).filter(Boolean);

  function idsMatching(kind, word) {
    const rows = [...word].length >= 3
      ? db.prepare("SELECT id FROM fts WHERE kind = ? AND fts MATCH ?").all(kind, `"${word.replace(/"/g, '""')}"`)
      : db.prepare("SELECT id FROM fts WHERE kind = ? AND instr(lower(body), lower(?)) > 0").all(kind, word);
    return new Set(rows.map((r) => r.id));
  }

  /** Document search: the whole trimmed query, as one case-insensitive substring. */
  function phrase(kind, text) {
    const q = String(text ?? "").trim();
    if (q === "") return { ids: [], partial: false };
    const rows = [...q].length >= 3
      ? db.prepare("SELECT id FROM fts WHERE kind = ? AND fts MATCH ?").all(kind, `"${q.replace(/"/g, '""')}"`)
      : db.prepare("SELECT id FROM fts WHERE kind = ? AND instr(lower(body), lower(?)) > 0").all(kind, q);
    return { ids: rows.map((r) => r.id).sort(), partial: false };
  }

  function search(kind, text, { fallback = true, nodeId } = {}) {
    const ws = words(text);
    if (ws.length === 0) return { ids: [], partial: false };
    const sets = ws.map((w) => idsMatching(kind, w));
    let and = sets[0];
    for (const s of sets.slice(1)) and = new Set([...and].filter((x) => s.has(x)));
    let ids = [...and];
    let partial = false;
    if (ids.length === 0 && fallback) {
      partial = true;
      ids = [...new Set(sets.flatMap((s) => [...s]))];
    }
    if (nodeId !== undefined) ids = ids.filter((k) => k.startsWith(`${safe(nodeId)}/`));
    return { ids: ids.sort(), partial };
  }

  // Filters over the index: parent (exact) and labels (all must match), as list_issues does.
  function listRows(kind, { parent, labels = [], includeArchived = false } = {}) {
    let sql = "SELECT id, parent, title FROM entries WHERE kind = ?";
    const args = [kind];
    if (kind === "node" && !includeArchived) sql += " AND archived = 0";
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

  // ---- writes take the lock; two writers cannot both hold it, and a lock left by a dead process is taken over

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
      return { nodes: listRows("node", filter).map((r) => ({ id: r.id, identifier: nodeIdentifier(r.id), title: r.title ?? "", parent: idOf(r.parent), labels: r.labels })), complete: true };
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
        indexNote(nodeId, id, file);
        indexNode(nodeId);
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
        indexDocument(String(id));
        return { version: next.version };
      });
    },

    // ---- searches: the same rules as the itsaplan adapter (see skills/store-contract/references/store-contract.md, section 2)

    async searchNodes(text) {
      return { ...search("node", text), complete: true };
    },

    async searchNotes(text, { nodeId } = {}) {
      const r = search("note", text, { fallback: false, nodeId });
      return { notes: r.ids.map((key) => { const [n, i] = key.split("/"); return { nodeId: n, id: i }; }), partial: false, complete: true };
    },

    async searchDocuments(text) {
      return { ...phrase("document", text), complete: true };
    },

    // ---- outside the contract (section 5): the store's own tools create nodes, documents and notes

    async createNode({ id, identifier = null, title = "", parent = null, labels = [], body = "", archived = false }) {
      return locked(() => {
        const file = fileFor.node(id);
        writeFile(file, renderFront({ id: String(id), identifier, title, parent: idOf(parent), labels: labels.map(String), archived: archived === true }, String(body)), { exclusive: true });
        indexNode(String(id));
        return { id: String(id) };
      });
    },

    async createDocument({ id, title = "", parent = null, text = "", version = 1 }) {
      return locked(() => {
        const file = fileFor.document(id);
        writeFile(file, renderFront({ id: String(id), title, parent: idOf(parent), version: Number(version) }, String(text)), { exclusive: true });
        indexDocument(String(id));
        return { id: String(id) };
      });
    },

    /** Writes a note. With `index: false` the caller reindexes later (a bulk import reopens the store). */
    async importNote(nodeId, id, body, replyTo = null, { index = true } = {}) {
      return locked(() => {
        const seq = Number(String(id).split("-").pop());
        const file = fileFor.note(nodeId, id);
        writeFile(file, renderFront({ id: String(id), nodeId: String(nodeId), seq, replyTo: idOf(replyTo), createdAt: new Date().toISOString() }, String(body)), { exclusive: true });
        if (index) {
          indexNote(nodeId, id, file);
          indexNode(nodeId);
        }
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
    for (const n of seed.notes ?? []) await store.importNote(n.nodeId, n.id, n.body, n.replyTo ?? null, { index: false });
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
  const noFallback = await store.searchNotes("second banana");
  check(noFallback.partial === false && noFallback.notes.length === 0, "notes match whole: no fallback to partial matches");
  const nodeFallback = await store.searchNodes("ledger banana");
  check(nodeFallback.partial === true && nodeFallback.ids.includes("2"), "nodes fall back to some-word matches, flagged partial");
  check((await store.searchNodes("LEDGER")).ids.includes("2") && (await store.searchNodes("edg")).ids.includes("2"), "search is case-insensitive and matches inside words");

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
  } else if (args[0] === "--init") {
    const dir = initFilesStore(args[1] ?? defaultStoreDir());
    console.log(`initialised ${dir}`);
  } else if (args[0] === "--seed" && args[1] && args[2]) {
    seedStore(args[1], JSON.parse(fs.readFileSync(args[2], "utf8"))).then(() => console.log(`seeded ${path.resolve(args[1])}`)).catch(fail);
  } else {
    console.error("usage: study-store.js --self-test | --init <dir> | --seed <dir> <seed.json>");
    process.exit(2);
  }
}
