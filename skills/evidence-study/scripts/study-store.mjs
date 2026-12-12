#!/usr/bin/env node
/**
 * The study store: the tooling-neutral surface that evidence-study's tools read and write through.
 *
 * The concepts and operations are defined in references/store-contract.md. This file is the
 * contract in code. Two adapters implement it:
 *   itsaplan  an It's a Plan project: REST reads, MCP writes
 *   files     a directory on disk: the reference adapter, needs no service
 *
 * Shapes (every id is an opaque string; `parent` is an id or null):
 *   Node      { id, title, parent, body }                  body is read separately
 *   Note      { id, body, replyTo, createdAt }             append-only; a fact is a note
 *   Document  { id, title, parent, text, version }         writes compare `version`
 *
 * Reads that can silently truncate return `complete`. A false `complete` means part of the store
 * was not read, so a caller must not treat a missing item as absent.
 *
 * Self-test:  node study-store.mjs --self-test
 */

import fs from "node:fs";
import os from "node:os";
import path from "node:path";

export class StoreError extends Error {}

export function createStore(options) {
  if (options.kind === "itsaplan") return itsaplanStore(options);
  if (options.kind === "files") return filesStore(options);
  throw new StoreError(`unknown store kind "${options.kind}"; expected itsaplan or files`);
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
 *   nodes.json              [{ id, title, parent, body }]
 *   documents/<id>.json     { id, title, parent, text, version }
 *   notes/<nodeId>.jsonl    one JSON note per line, append-only
 */
function filesStore({ dir }) {
  if (!dir) throw new StoreError("the files store needs a directory");
  const root = path.resolve(dir);
  const nodesPath = path.join(root, "nodes.json");
  const documentsDir = path.join(root, "documents");
  const notesDir = path.join(root, "notes");

  const readNodes = () => (fs.existsSync(nodesPath) ? JSON.parse(fs.readFileSync(nodesPath, "utf8")) : []);
  const documentPath = (id) => path.join(documentsDir, `${id}.json`);
  const readDocumentFile = (id) => {
    const file = documentPath(id);
    if (!fs.existsSync(file)) throw new StoreError(`document ${id} not found in ${root}`);
    return JSON.parse(fs.readFileSync(file, "utf8"));
  };

  return {
    kind: "files",
    describe: () => `files store ${root}`,

    async listNodes() {
      return {
        nodes: readNodes().map((n) => ({ id: idOf(n.id), identifier: null, title: n.title ?? "", parent: idOf(n.parent) })),
        complete: true,
      };
    },

    async readNode(id) {
      const n = readNodes().find((node) => String(node.id) === String(id));
      if (!n) throw new StoreError(`node ${id} not found in ${root}`);
      return { id: idOf(n.id), title: n.title ?? "", parent: idOf(n.parent), body: String(n.body ?? "") };
    },

    async listNotes(nodeId) {
      const file = path.join(notesDir, `${nodeId}.jsonl`);
      if (!fs.existsSync(file)) return { notes: [], complete: true };
      const notes = fs
        .readFileSync(file, "utf8")
        .split("\n")
        .filter((line) => line.trim() !== "")
        .map((line) => JSON.parse(line));
      return { notes, complete: true };
    },

    async appendNote(nodeId, body, { replyTo = null } = {}) {
      fs.mkdirSync(notesDir, { recursive: true });
      const file = path.join(notesDir, `${nodeId}.jsonl`);
      const count = fs.existsSync(file) ? fs.readFileSync(file, "utf8").split("\n").filter((l) => l.trim()).length : 0;
      const note = { id: `${nodeId}-${count + 1}`, body, replyTo: idOf(replyTo), createdAt: new Date().toISOString() };
      fs.appendFileSync(file, `${JSON.stringify(note)}\n`, "utf8");
      return { id: note.id };
    },

    async listDocuments() {
      if (!fs.existsSync(documentsDir)) return { documents: [], complete: true };
      const documents = fs
        .readdirSync(documentsDir)
        .filter((f) => f.endsWith(".json"))
        .map((f) => JSON.parse(fs.readFileSync(path.join(documentsDir, f), "utf8")))
        .map((d) => ({ id: idOf(d.id), title: d.title ?? "", parent: idOf(d.parent) }));
      return { documents, complete: true };
    },

    async readDocument(id) {
      const d = readDocumentFile(id);
      return { id: idOf(d.id), title: d.title ?? "", parent: idOf(d.parent), text: String(d.text ?? ""), version: d.version };
    },

    async writeDocument(id, text, version) {
      const current = readDocumentFile(id);
      if (Number(version) !== Number(current.version)) {
        throw new StoreError(`stale write to ${id}: expected version ${version}, store has ${current.version}`);
      }
      const next = { ...current, text, version: current.version + 1 };
      fs.writeFileSync(documentPath(id), `${JSON.stringify(next, null, 2)}\n`, "utf8");
      return { version: next.version };
    },
  };
}

// ---------------------------------------------------------------- self-test

async function selfTest() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "study-store-"));
  const check = (condition, message) => {
    if (!condition) throw new Error(`self-test failed: ${message}`);
  };
  fs.writeFileSync(
    path.join(dir, "nodes.json"),
    JSON.stringify([
      { id: "1", title: "[STUDY] fixture", parent: null, body: "" },
      { id: "2", title: "[LEDGER] Facts", parent: "1", body: "" },
    ]),
  );
  const store = createStore({ kind: "files", dir });

  const nodes = await store.listNodes();
  check(nodes.complete && nodes.nodes.length === 2, "listNodes returns both nodes, complete");
  check((await store.readNode("2")).parent === "1", "readNode keeps the parent id");

  check((await store.listNotes("2")).notes.length === 0, "an empty ledger lists no notes");
  const first = await store.appendNote("2", "**F1** first fact");
  await store.appendNote("2", "**F2** second fact", { replyTo: first.id });
  const ledger = await store.listNotes("2");
  check(ledger.notes.length === 2 && ledger.notes[1].replyTo === first.id, "appended notes keep order and replyTo");

  fs.mkdirSync(path.join(dir, "documents"));
  fs.writeFileSync(
    path.join(dir, "documents", "5.json"),
    JSON.stringify({ id: "5", title: "Study map", parent: null, text: "map v1", version: 1 }),
  );
  const doc = await store.readDocument("5");
  check(doc.text === "map v1" && doc.version === 1, "readDocument returns text and version");
  await store.writeDocument("5", "map v2", 1);
  let refused = false;
  try {
    await store.writeDocument("5", "stale", 1);
  } catch (error) {
    refused = error instanceof StoreError;
  }
  check(refused, "a stale version is refused");
  check((await store.readDocument("5")).text === "map v2", "the accepted write is stored");

  fs.rmSync(dir, { recursive: true, force: true });
  console.log("study-store self-test passed: files adapter satisfies the contract");
}

if (process.argv[1] && path.resolve(process.argv[1]) === path.resolve(new URL(import.meta.url).pathname)) {
  if (process.argv.includes("--self-test")) {
    selfTest().catch((error) => {
      console.error(error.message);
      process.exit(1);
    });
  } else {
    console.error("usage: study-store.mjs --self-test  (the store is used through createStore in other tools)");
    process.exit(2);
  }
}
