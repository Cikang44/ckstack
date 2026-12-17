#!/usr/bin/env bun
/**
 * The store daemon (S-004, FR-109): the study store's tools over MCP (protocol 2025-03-26) on 127.0.0.1. A refused request
 * runs nothing. Checked in order: peer is loopback; Host is 127.0.0.1 or localhost with the port; no Origin header; bearer
 * token equals the token file; POST /mcp; MCP-Protocol-Version, if sent, is 2025-03-26. Every message and tool argument is
 * checked with Valibot before it runs (-32602); a tool with no access entry is refused. Writes (access "lead") run in order
 * per store, and a write and its wait share 30 s. Only files stores are served until S-006. Home: CKSTACK_DAEMON_HOME
 * (default ~/.ckstack/store-daemon) holds `token` (mode 600) and `config.json` (`port`, default 47964; 0 picks a free port
 * and writes it back). A port in use exits, naming it. `--test-bind <address>` (access test only) binds that address.
 */
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import * as v from "valibot";
import { filesStoreInitialised, openStore, StoreError, type Store } from "./study-store.js";
import { STORE_TOOLS, storeToolList, type StoreTool } from "./store-tools.js";
export const PROTOCOL_VERSION = "2025-03-26";
const DEFAULT_PORT = 47964;
const WRITE_BOUND_MS = 30_000;
const UPSTREAM_TIMEOUT_MS = 20_000;
const MAX_BODY_BYTES = 1 << 20;
const CALLER_REFUSED = -32001;
const INVALID_PARAMS = -32602;

type Id = string | number | null;
class RpcError extends Error { constructor(readonly code: number, message: string) { super(message); } }

const plainObject = v.custom<Record<string, unknown>>((x) => typeof x === "object" && x !== null && !Array.isArray(x), "expected an object");
const idSchema = v.union([v.string(), v.number()]);
/** A request has an id; a notification has none. */
const envelope = v.object({ jsonrpc: v.literal("2.0"), id: v.optional(idSchema), method: v.string(), params: v.optional(plainObject) });
const initializeParams = v.looseObject({ protocolVersion: v.string() });
const toolCallParams = v.looseObject({ name: v.string(), arguments: v.optional(plainObject) });
const configFile = v.looseObject({ port: v.optional(v.pipe(v.number(), v.integer(), v.minValue(0), v.maxValue(65535)), DEFAULT_PORT) });
/** The tools served: those with a read or lead access entry. A tool with none is refused. */
const SERVED = new Map<string, StoreTool>(STORE_TOOLS.filter((t) => t.access === "read" || t.access === "lead").map((t): [string, StoreTool] => [t.name, t]));

function check<S extends v.GenericSchema>(schema: S, input: unknown, what: string): v.InferOutput<S> {
  const result = v.safeParse(schema, input);
  if (result.success) return result.output;
  const issues = result.issues.slice(0, 3).map((i) => [(i.path ?? []).map((p) => String(p.key)).join("."), i.message].filter(Boolean).join(": "));
  throw new RpcError(INVALID_PARAMS, `invalid ${what}: ${issues.join("; ")}`);
}

function rpcError(status: number, id: Id, code: number, message: string, headers: Record<string, string> = {}) {
  return Response.json({ jsonrpc: "2.0", id, error: { code, message } }, { status, headers });
}
const refused = (status: number, message: string, headers: Record<string, string> = {}) => rpcError(status, null, CALLER_REFUSED, `refused: ${message}`, headers);

function isLoopback(address: string | undefined): boolean {
  const bare = (address ?? "").replace(/^::ffff:/, "");
  return bare === "::1" || /^127\.\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(bare);
}

function tokenMatches(header: string | null, token: string): boolean {
  const given = Buffer.from(header?.match(/^Bearer (.+)$/)?.[1] ?? "");
  const want = Buffer.from(token);
  return given.length === want.length && crypto.timingSafeEqual(given, want);
}

function readConfig(home: string) {
  const file = path.join(home, "config.json");
  const raw = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, "utf8")) : {};
  return { file, raw, port: check(configFile, raw, `config ${file}`).port };
}

/** Made on first start by an exclusive create (flag wx, which does not follow a link), mode 600. */
function loadToken(home: string): string {
  const file = path.join(home, "token");
  if (!fs.existsSync(file)) fs.writeFileSync(file, `${crypto.randomBytes(32).toString("hex")}\n`, { mode: 0o600, flag: "wx" });
  const info = fs.lstatSync(file);
  if (!info.isFile()) throw new Error(`${file} must be a regular file, not a link`);
  if ((info.mode & 0o077) !== 0) throw new Error(`${file} must be mode 600`);
  const token = fs.readFileSync(file, "utf8").trim();
  if (!token) throw new Error(`${file} is empty`);
  return token;
}

function storeDir(spec: { kind: string; dir?: string }): string {
  if (spec.kind !== "files") throw new RpcError(INVALID_PARAMS, "only files stores are served until S-006");
  if (!spec.dir) throw new RpcError(INVALID_PARAMS, "a files store needs dir");
  return path.resolve(spec.dir);
}

/** One open store per folder. A folder with no store is an error: the daemon does not create one. */
const opened = new Map<string, Promise<Store>>();
function openCached(dir: string): Promise<Store> {
  if (!opened.has(dir)) {
    const missing = () => Promise.reject(new StoreError(`no study store at ${dir}; the daemon does not create one`));
    const pending = filesStoreInitialised(dir) ? openStore({ kind: "files", dir }, { ask: missing }) : missing();
    opened.set(dir, pending); pending.catch(() => opened.delete(dir));
  }
  return opened.get(dir) as Promise<Store>;
}

const writeQueues = new Map<string, Promise<void>>();
/** Runs a write after the earlier writes to its store. The wait and the write share one 30 s bound. */
function queueWrite<T>(key: string, write: () => T | Promise<T>): Promise<T> {
  const deadline = Date.now() + WRITE_BOUND_MS;
  const done = (writeQueues.get(key) ?? Promise.resolve()).then(() => {
    const left = deadline - Date.now();
    if (left <= 0) throw new Error(`the write was not run: it waited ${WRITE_BOUND_MS / 1000} s for earlier writes`);
    let timer: ReturnType<typeof setTimeout> | undefined;
    const expired = new Promise<never>((_, reject) => { timer = setTimeout(() => reject(new Error(`the write did not finish within ${WRITE_BOUND_MS / 1000} s`)), left); });
    return Promise.race([Promise.resolve().then(write), expired]).finally(() => clearTimeout(timer));
  });
  writeQueues.set(key, done.then(() => undefined, () => undefined));
  return done;
}

/** Every upstream call goes through this, so none runs without an abort timeout. */
export function upstreamFetch(input: string | URL | Request, init: RequestInit = {}): Promise<Response> {
  const timeout = AbortSignal.timeout(UPSTREAM_TIMEOUT_MS);
  return fetch(input, { ...init, signal: init.signal ? AbortSignal.any([init.signal, timeout]) : timeout });
}

async function callTool(params: Record<string, unknown>): Promise<unknown> {
  const { name, arguments: given } = check(toolCallParams, params, "tools/call");
  const tool = SERVED.get(name);
  if (!tool) throw new RpcError(INVALID_PARAMS, `unknown tool ${name}: it has no access entry, so it is refused`);
  const { store: spec, ...args } = check(tool.input, given ?? {}, `arguments of ${name}`) as { store: { kind: string; dir?: string } } & Record<string, unknown>;
  const dir = storeDir(spec);
  try {
    const store = await openCached(dir);
    const value = tool.access === "lead" ? await queueWrite(dir, () => tool.run(store, args)) : await tool.run(store, args);
    return { content: [{ type: "text", text: JSON.stringify(value) }, { type: "text", text: `store: ${store.describe()}` }] };
  } catch (error) {
    return { isError: true, content: [{ type: "text", text: (error as Error).message }] };
  }
}

async function dispatch(method: string, params: Record<string, unknown>): Promise<unknown> {
  switch (method) {
    case "initialize":
      check(initializeParams, params, "initialize params");
      return { protocolVersion: PROTOCOL_VERSION, capabilities: { tools: {} }, serverInfo: { name: "study-store-daemon", version: "1" } };
    case "ping": return {};
    case "tools/list": return { tools: storeToolList.filter((t) => SERVED.has(t.name)) };
    case "tools/call": return callTool(params);
    default: throw new RpcError(-32601, `method not found: ${method}`);
  }
}

function idOf(raw: unknown): Id {
  const id = (raw as { id?: unknown } | null)?.id;
  return typeof id === "string" || typeof id === "number" ? id : null;
}

async function handleMessage(req: Request): Promise<Response> {
  const text = await req.text();
  if (Buffer.byteLength(text) > MAX_BODY_BYTES) return rpcError(413, null, -32600, "message too large");
  let raw: unknown;
  try { raw = JSON.parse(text); } catch { return rpcError(400, null, -32700, "parse error: the body is not JSON"); }
  const id = idOf(raw);
  const isRequest = typeof raw === "object" && raw !== null && "id" in raw;
  try {
    const message = check(envelope, raw, "JSON-RPC message");
    if (!isRequest) return new Response(null, { status: 202 }); // a notification takes no reply
    return Response.json({ jsonrpc: "2.0", id, result: await dispatch(message.method, message.params ?? {}) });
  } catch (error) {
    if (error instanceof RpcError) return rpcError(200, id, error.code, error.message);
    console.error(`store daemon: ${(error as Error).stack ?? error}`);
    return rpcError(500, id, -32603, "internal error");
  }
}

async function handle(req: Request, server: { port: number | undefined; requestIP(r: Request): { address: string } | null }, token: string) {
  if (!isLoopback(server.requestIP(req)?.address)) return refused(403, "the caller is not on loopback");
  const host = req.headers.get("host");
  if (host !== `127.0.0.1:${server.port}` && host !== `localhost:${server.port}`) return refused(403, `the Host header must be 127.0.0.1:${server.port} or localhost:${server.port}`);
  if (req.headers.has("origin")) return refused(403, "a request with an Origin header is not accepted");
  if (!tokenMatches(req.headers.get("authorization"), token)) return refused(401, "the bearer token is missing or wrong", { "www-authenticate": "Bearer" });
  if (new URL(req.url).pathname !== "/mcp") return rpcError(404, null, -32600, "not found: the daemon serves /mcp");
  if (req.method !== "POST") return rpcError(405, null, -32600, "only POST is served on /mcp", { allow: "POST" });
  const version = req.headers.get("mcp-protocol-version");
  if (version !== null && version !== PROTOCOL_VERSION) return rpcError(400, null, -32600, `unsupported MCP-Protocol-Version ${version}; the daemon speaks ${PROTOCOL_VERSION}`);
  return handleMessage(req);
}

function listen(address: string, port: number, token: string) {
  try {
    return Bun.serve({ hostname: address, port, fetch: (req, server) => handle(req, server, token) });
  } catch (error) {
    if ((error as { code?: string }).code !== "EADDRINUSE") throw error;
    console.error(`store daemon: port ${port} is in use, so the daemon is exiting. It never picks another port.`);
    process.exit(1);
  }
}

function main(): void {
  const home = process.env.CKSTACK_DAEMON_HOME ?? path.join(os.homedir(), ".ckstack", "store-daemon");
  const at = process.argv.indexOf("--test-bind");
  const testBind = at < 0 ? undefined : process.argv[at + 1];
  if (at >= 0 && !testBind) throw new Error("--test-bind needs an address");
  fs.mkdirSync(home, { recursive: true, mode: 0o700 });
  const config = readConfig(home);
  const address = testBind ?? "127.0.0.1";
  const server = listen(address, config.port, loadToken(home));
  if (config.port === 0 && server.port !== undefined) {
    fs.writeFileSync(config.file, `${JSON.stringify({ ...config.raw, port: server.port }, null, 2)}\n`, { mode: 0o600 });
  }
  if (testBind) console.log(`TEST ONLY: bound to ${testBind}, not to loopback`);
  console.log(`store daemon listening on ${address}:${server.port} (home ${home})`);
}
try { main(); } catch (error) { console.error(`store daemon: ${(error as Error).message}`); process.exit(1); }
