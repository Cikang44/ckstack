#!/usr/bin/env bun
/**
 * The study store as an MCP server over stdio (JSON-RPC 2.0). Each call names its store, and this process opens it: a
 * files store from its folder, or itsaplan from a project, an origin and a key file (FR-150, FR-151). Each line and each
 * tool's arguments are checked with Valibot before anything runs. One line is handled at a time, so a read sees every
 * write sent before it. A files store's own lock orders the writes of two servers.
 */
import path from "node:path";
import readline from "node:readline";
import * as v from "valibot";
import { STORE_TOOLS, storeToolList, type Args } from "./store-tools.js";
import { createStore, filesStoreInitialised, readKey, StoreError, type Store } from "./study-store.js";

const PROTOCOL_VERSION = "2025-03-26";
const PARSE_ERROR = -32700;
const INVALID_PARAMS = -32602;
const METHOD_NOT_FOUND = -32601;
const INTERNAL_ERROR = -32603;
const STORE_HINT = "choose a store for this call: store {kind:'files', dir} or {kind:'itsaplan', project, base, keyFile}";

const idSchema = v.union([v.string(), v.number()]);
/** The envelope of a message: a request has an id, a notification has none. */
const envelope = v.object({ jsonrpc: v.literal("2.0"), id: v.optional(idSchema), method: v.string(), params: v.optional(v.record(v.string(), v.unknown())) });
const callParams = v.looseObject({ name: v.string(), arguments: v.optional(v.record(v.string(), v.unknown())) });
const tools = new Map(STORE_TOOLS.map((tool) => [tool.name, tool]));

type Reply = Record<string, unknown>;
class RpcError extends Error { constructor(readonly code: number, message: string) { super(message); } }

function issues(result: { issues: readonly v.BaseIssue<unknown>[] }): string {
  return result.issues.slice(0, 3).map((i) => [(i.path ?? []).map((p) => String(p.key)).join("."), i.message].filter(Boolean).join(": ")).join("; ");
}

const opened = new Map<string, Store>();

/** The store a call names. A files store is opened once a folder; a server never creates one. */
function storeFor(spec: { kind: "files" | "itsaplan"; dir?: string; project?: string; base?: string; keyFile?: string }): Store {
  if (spec.kind === "itsaplan") return createStore({ kind: "itsaplan", base: spec.base, scope: spec.project, key: readKey(spec.keyFile) });
  if (!spec.dir) throw new StoreError("the files store needs a dir");
  const dir = path.resolve(spec.dir);
  if (!filesStoreInitialised(dir)) throw new StoreError(`no study store at ${dir}; create it with: bun study-store.ts --init ${dir}`);
  let store = opened.get(dir);
  if (!store) opened.set(dir, (store = createStore({ kind: "files", dir })));
  return store;
}

function hasStore(args: Args): boolean {
  const store = args.store;
  return typeof store === "object" && store !== null && (store.kind === "files" || store.kind === "itsaplan");
}

/** The reply to one request: a result, or a refusal (RpcError). A store that says no is a result with isError. */
async function route(raw: unknown): Promise<Reply | undefined> {
  const message = v.safeParse(envelope, raw);
  if (!message.success) throw new RpcError(INVALID_PARAMS, `invalid JSON-RPC message: ${issues(message)}`);
  const { id, method, params = {} } = message.output;
  const reply = (result: unknown): Reply => ({ jsonrpc: "2.0", id, result });
  if (method === "initialize") return reply({ protocolVersion: PROTOCOL_VERSION, capabilities: { tools: {} }, serverInfo: { name: "study-store", version: "3" } });
  if (id === undefined) return undefined; // a notification
  if (method === "ping") return reply({});
  if (method === "tools/list") return reply({ tools: storeToolList });
  if (method !== "tools/call") throw new RpcError(METHOD_NOT_FOUND, `unknown method ${method}`);
  const call = v.safeParse(callParams, params);
  if (!call.success) throw new RpcError(INVALID_PARAMS, `invalid tools/call params: ${issues(call)}`);
  const tool = tools.get(call.output.name);
  if (!tool) throw new RpcError(INVALID_PARAMS, `unknown tool ${call.output.name}`);
  const args: Args = call.output.arguments ?? {};
  if (!hasStore(args)) return reply({ isError: true, content: [{ type: "text", text: STORE_HINT }] });
  const checked = v.safeParse(tool.input, args);
  if (!checked.success) throw new RpcError(INVALID_PARAMS, `invalid arguments of ${tool.name}: ${issues(checked)}`);
  try {
    const store = storeFor(args.store);
    const result = await tool.run(store, args);
    return reply({ content: [{ type: "text", text: JSON.stringify(result) }, { type: "text", text: `store: ${store.describe()}` }] });
  } catch (error) {
    return reply({ isError: true, content: [{ type: "text", text: (error as Error).message }] });
  }
}

function idOf(raw: unknown): string | number | null {
  const id = (raw as { id?: unknown } | null)?.id;
  return typeof id === "string" || typeof id === "number" ? id : null;
}

/** The reply to one stdio line, or none for a notification. A failure is a JSON-RPC error with the request's id. */
async function answer(line: string): Promise<Reply | undefined> {
  let raw: unknown;
  try {
    raw = JSON.parse(line);
  } catch {
    return { jsonrpc: "2.0", id: null, error: { code: PARSE_ERROR, message: "parse error: the line is not JSON" } };
  }
  const isRequest = typeof raw === "object" && raw !== null && "id" in raw;
  const id = idOf(raw);
  try {
    const reply = await route(raw);
    return isRequest ? reply : undefined;
  } catch (error) {
    const code = error instanceof RpcError ? error.code : INTERNAL_ERROR;
    const message = (error as Error).message;
    if (!isRequest) {
      process.stderr.write(`study-store: ${message}\n`);
      return undefined;
    }
    return { jsonrpc: "2.0", id, error: { code, message } };
  }
}

const send = (reply: Reply) => process.stdout.write(`${JSON.stringify(reply)}\n`);
// One line at a time, in order.
let inOrder: Promise<void> = Promise.resolve();
readline.createInterface({ input: process.stdin }).on("line", (line) => {
  if (!line.trim()) return;
  inOrder = inOrder
    .then(() => answer(line))
    .then((reply) => {
      if (reply) send(reply);
    })
    .catch((error) => {
      process.stderr.write(`study-store: ${(error as Error).message}\n`);
    });
});
