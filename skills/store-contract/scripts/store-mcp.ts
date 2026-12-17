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
 * The tools themselves, with their names, schemas and handlers, are in store-tools.ts.
 */
import fs from "node:fs";
import readline from "node:readline";
import { openStore, StoreError, type Store, type StoreOptions } from "./study-store.js";
import { storeTool, storeToolList, type Args } from "./store-tools.js";

/** The `store` object a call carries, as the client sent it: untrusted JSON. */
type StoreArg = { kind?: string; dir?: string; project?: string; base?: string; keyFile?: string };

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

const send = (message: unknown) => process.stdout.write(`${JSON.stringify(message)}\n`);

async function dispatch(method: string, params: Args): Promise<unknown> {
  if (method === "initialize") {
    return { protocolVersion: "2024-11-05", capabilities: { tools: {} }, serverInfo: { name: "study-store", version: "2" } };
  }
  if (method === "tools/list") return { tools: storeToolList };
  if (method === "tools/call") {
    const tool = storeTool(params.name);
    const args: Args = params.arguments ?? {};
    try {
      const store = await storeFor(args.store);
      const { store: _ignored, ...rest } = args;
      const result = await tool.run(store, rest);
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
