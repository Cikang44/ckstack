#!/usr/bin/env node
/**
 * The study store as an MCP server (stdio, JSON-RPC 2.0). Any agent can call the store's operations
 * through these tools, with the same adapter and rules as the validators (see study-store.js).
 *
 * Configuration (environment):
 *   STUDY_STORE_KIND=files|itsaplan      default files
 *   files:     STUDY_STORE_DIR           the store folder; default .ckstack/ at the git root
 *   itsaplan:  STUDY_STORE_PROJECT, STUDY_STORE_BASE, STUDY_STORE_KEY_FILE (the key is read from the file, never printed)
 *
 * The server does not create a store. Without one it exits with the reason, so a missing store is never silent.
 */
import fs from "node:fs";
import readline from "node:readline";
import { openStore, StoreError } from "./study-store.js";

const env = process.env;
const kind = env.STUDY_STORE_KIND ?? "files";
const config =
  kind === "files"
    ? { kind, dir: env.STUDY_STORE_DIR }
    : {
        kind,
        base: env.STUDY_STORE_BASE,
        scope: env.STUDY_STORE_PROJECT,
        key: env.STUDY_STORE_KEY_FILE ? fs.readFileSync(env.STUDY_STORE_KEY_FILE, "utf8").trim() : undefined,
      };

// Opened once. A server has no terminal to ask on, so a missing store is refused, not created.
let storePromise = null;
const store = () => {
  if (!storePromise) {
    storePromise = openStore(config, {
      ask: async () => {
        throw new StoreError("no study store here: set STUDY_STORE_DIR to an existing store, or run study-store.js --init");
      },
    });
  }
  return storePromise;
};

const str = { type: "string" };
const optStr = { type: ["string", "null"] };
const labels = { type: "array", items: str };
const TOOLS = [
  { name: "store_list_nodes", description: "List the nodes of the study store. Filter by parent (id or null for roots) and labels (all must match).", inputSchema: { type: "object", properties: { parent: optStr, labels } } },
  { name: "store_read_node", description: "Read one node: its title, parent and body.", inputSchema: { type: "object", properties: { id: str }, required: ["id"] } },
  { name: "store_list_notes", description: "List every note on a node, in order, with replyTo and createdAt. Check `complete`.", inputSchema: { type: "object", properties: { nodeId: str }, required: ["nodeId"] } },
  { name: "store_append_note", description: "Append a note to a node. Notes are append-only; a correction is a new note with replyTo set.", inputSchema: { type: "object", properties: { nodeId: str, body: str, replyTo: optStr }, required: ["nodeId", "body"] } },
  { name: "store_list_documents", description: "List the documents, optionally filtered by parent.", inputSchema: { type: "object", properties: { parent: optStr, labels } } },
  { name: "store_read_document", description: "Read one document: its text and version.", inputSchema: { type: "object", properties: { id: str }, required: ["id"] } },
  { name: "store_write_document", description: "Write a document. `version` must be the version you read; a stale version is refused.", inputSchema: { type: "object", properties: { id: str, text: str, version: { type: "number" } }, required: ["id", "text", "version"] } },
  { name: "store_search_nodes", description: "Search nodes: every word must occur (case-insensitive substring); with no full match, items with some words are returned with partial true.", inputSchema: { type: "object", properties: { text: str }, required: ["text"] } },
  { name: "store_search_notes", description: "Search note bodies: every word must occur in one note. Optionally within one node.", inputSchema: { type: "object", properties: { text: str, nodeId: optStr }, required: ["text"] } },
  { name: "store_search_documents", description: "Search documents: the whole query as one phrase, case-insensitive.", inputSchema: { type: "object", properties: { text: str }, required: ["text"] } },
];

const handlers = {
  store_list_nodes: (s, a) => s.listNodes({ parent: a.parent, labels: a.labels }),
  store_read_node: (s, a) => s.readNode(a.id),
  store_list_notes: (s, a) => s.listNotes(a.nodeId),
  store_append_note: (s, a) => s.appendNote(a.nodeId, a.body, { replyTo: a.replyTo ?? null }),
  store_list_documents: (s, a) => s.listDocuments({ parent: a.parent, labels: a.labels }),
  store_read_document: (s, a) => s.readDocument(a.id),
  store_write_document: (s, a) => s.writeDocument(a.id, a.text, a.version),
  store_search_nodes: (s, a) => s.searchNodes(a.text),
  store_search_notes: (s, a) => s.searchNotes(a.text, { nodeId: a.nodeId }),
  store_search_documents: (s, a) => s.searchDocuments(a.text),
};

const send = (message) => process.stdout.write(`${JSON.stringify(message)}\n`);

async function dispatch(method, params) {
  if (method === "initialize") {
    return { protocolVersion: "2024-11-05", capabilities: { tools: {} }, serverInfo: { name: "study-store", version: "1" } };
  }
  if (method === "tools/list") return { tools: TOOLS };
  if (method === "tools/call") {
    const handler = handlers[params.name];
    if (!handler) throw new Error(`unknown tool ${params.name}`);
    try {
      const result = await handler(await store(), params.arguments ?? {});
      return { content: [{ type: "text", text: JSON.stringify(result) }] };
    } catch (error) {
      return { isError: true, content: [{ type: "text", text: error.message }] };
    }
  }
  throw Object.assign(new Error(`unknown method ${method}`), { code: -32601 });
}

readline.createInterface({ input: process.stdin }).on("line", async (line) => {
  if (!line.trim()) return;
  let msg;
  try {
    msg = JSON.parse(line);
  } catch {
    return send({ jsonrpc: "2.0", id: null, error: { code: -32700, message: "parse error" } });
  }
  if (msg.id === undefined) return; // a notification takes no reply
  try {
    send({ jsonrpc: "2.0", id: msg.id, result: await dispatch(msg.method, msg.params ?? {}) });
  } catch (error) {
    send({ jsonrpc: "2.0", id: msg.id, error: { code: error.code ?? -32000, message: error.message } });
  }
});
