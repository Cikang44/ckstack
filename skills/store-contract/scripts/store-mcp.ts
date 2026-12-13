#!/usr/bin/env bun
/**
 * The study store as an MCP server (stdio, JSON-RPC 2.0). Every tool call names its store, so the choice is
 * the session's, not the server's. Stores are opened once per configuration and reused.
 *
 * Each call's arguments carry a `store` object:
 *   { "kind": "files", "dir": "<store folder>" }
 *   { "kind": "itsaplan", "project": "<project key>", "base": "<origin>", "keyFile": "<path to the key file>" }
 * A call without one is refused. The key is read from its file and is never printed or returned.
 * The server does not create a store: a missing one is an error that says so.
 */
import fs from "node:fs";
import readline from "node:readline";
import { openStore, StoreError, type Store, type StoreOptions } from "./study-store.js";

/** The `store` object a call carries, as the client sent it: untrusted JSON. */
type StoreArg = { kind?: string; dir?: string; project?: string; base?: string; keyFile?: string };
/** A tool's arguments: untrusted JSON, checked by each handler's use of it. */
type Args = Record<string, any>;

const str = { type: "string" };
const optStr = { type: ["string", "null"] };
const labels = { type: "array", items: str };
const storeArg = {
  type: "object",
  description: "The store this call uses: {kind:'files', dir} or {kind:'itsaplan', project, base, keyFile}.",
  properties: { kind: { enum: ["files", "itsaplan"] }, dir: str, project: str, base: str, keyFile: str },
  required: ["kind"],
};
const withStore = (properties = {}, required: string[] = []) => ({ type: "object", properties: { store: storeArg, ...properties }, required: ["store", ...required] });
const TOOLS = [
  { name: "store_list_nodes", description: "List the nodes of the study store. Filter by parent (id or null for roots) and labels (all must match).", inputSchema: withStore({ parent: optStr, labels }) },
  { name: "store_read_node", description: "Read one node: its title, parent and body.", inputSchema: withStore({ id: str }, ["id"]) },
  { name: "store_list_notes", description: "List every note on a node, in order, with replyTo and createdAt. Check `complete`.", inputSchema: withStore({ nodeId: str }, ["nodeId"]) },
  { name: "store_append_note", description: "Append a note to a node. Notes are append-only; a correction is a new note with replyTo set.", inputSchema: withStore({ nodeId: str, body: str, replyTo: optStr }, ["nodeId", "body"]) },
  { name: "store_list_documents", description: "List the documents, optionally filtered by parent.", inputSchema: withStore({ parent: optStr, labels }) },
  { name: "store_read_document", description: "Read one document: its text and version.", inputSchema: withStore({ id: str }, ["id"]) },
  { name: "store_write_document", description: "Write a document. `version` must be the version you read; a stale version is refused.", inputSchema: withStore({ id: str, text: str, version: { type: "number" } }, ["id", "text", "version"]) },
  { name: "store_search_nodes", description: "Search nodes: every word must occur (case-insensitive substring); with no full match, items with some words are returned with partial true.", inputSchema: withStore({ text: str }, ["text"]) },
  { name: "store_search_notes", description: "Search note bodies: every word must occur in one note. Optionally within one node.", inputSchema: withStore({ text: str, nodeId: optStr }, ["text"]) },
  { name: "store_search_documents", description: "Search documents: the whole query as one phrase, case-insensitive.", inputSchema: withStore({ text: str }, ["text"]) },
];

// One open store per configuration. The key is part of the cache key only as a file path, never as a value.
const opened = new Map<string, Promise<Store>>();
function storeFor(spec: StoreArg | undefined): Promise<Store> {
  if (!spec || (spec.kind !== "files" && spec.kind !== "itsaplan")) {
    throw new StoreError("choose a store for this call: store {kind:'files', dir} or {kind:'itsaplan', project, base, keyFile}");
  }
  const cacheKey = JSON.stringify(spec);
  if (!opened.has(cacheKey)) {
    const config: StoreOptions =
      spec.kind === "files"
        ? { kind: "files", dir: spec.dir }
        : {
            kind: "itsaplan",
            base: spec.base,
            scope: spec.project,
            key: spec.keyFile ? fs.readFileSync(spec.keyFile, "utf8").trim() : undefined,
          };
    opened.set(cacheKey, openStore(config, {
      ask: async () => {
        throw new StoreError(`no study store at ${spec.dir ?? spec.project}: the server does not create one`);
      },
    }));
  }
  return opened.get(cacheKey)!;
}

const handlers: Record<string, (s: Store, a: Args) => unknown> = {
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

const send = (message: unknown) => process.stdout.write(`${JSON.stringify(message)}\n`);

async function dispatch(method: string, params: Args): Promise<unknown> {
  if (method === "initialize") {
    return { protocolVersion: "2024-11-05", capabilities: { tools: {} }, serverInfo: { name: "study-store", version: "2" } };
  }
  if (method === "tools/list") return { tools: TOOLS };
  if (method === "tools/call") {
    const handler = handlers[params.name];
    if (!handler) throw new Error(`unknown tool ${params.name}`);
    const args: Args = params.arguments ?? {};
    try {
      const store = await storeFor(args.store);
      const { store: _ignored, ...rest } = args;
      const result = await handler(store, rest);
      return { content: [{ type: "text", text: JSON.stringify(result) }, { type: "text", text: `store: ${store.describe()}` }] };
    } catch (error) {
      return { isError: true, content: [{ type: "text", text: (error as Error).message }] };
    }
  }
  throw Object.assign(new Error(`unknown method ${method}`), { code: -32601 });
}

readline.createInterface({ input: process.stdin }).on("line", async (line) => {
  if (!line.trim()) return;
  let msg: Args;
  try {
    msg = JSON.parse(line);
  } catch {
    return send({ jsonrpc: "2.0", id: null, error: { code: -32700, message: "parse error" } });
  }
  if (msg.id === undefined) return; // a notification takes no reply
  try {
    send({ jsonrpc: "2.0", id: msg.id, result: await dispatch(msg.method, msg.params ?? {}) });
  } catch (error) {
    send({ jsonrpc: "2.0", id: msg.id, error: { code: (error as { code?: number }).code ?? -32000, message: (error as Error).message } });
  }
});
