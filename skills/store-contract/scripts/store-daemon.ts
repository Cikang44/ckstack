#!/usr/bin/env bun
/**
 * The store daemon (S-004, FR-109): the study store's tools served over MCP (Streamable HTTP, protocol 2025-03-26) on
 * 127.0.0.1. Writes to one store are queued here, so they run one at a time in arrival order.
 *
 * Every request is checked in this order, and a refused request runs nothing and gets a JSON-RPC error:
 *   1. the peer address is loopback;
 *   2. the Host header is 127.0.0.1:<port> or localhost:<port>;
 *   3. no Origin header is present;
 *   4. the bearer token equals the content of the token file.
 * Then the request must be POST /mcp, and an MCP-Protocol-Version header, if sent, must be 2025-03-26.
 *
 * Every JSON-RPC message, and every tool's arguments, is checked with a Valibot schema before anything runs. A failing
 * message or argument gets JSON-RPC error -32602. A tool with no access entry in store-tools.ts is refused. Access is
 * not enforced beyond that yet (S-010). A write is a tool with access "lead". The 30-second bound of a write covers
 * the wait for earlier writes to its store and the write itself.
 *
 * Only files stores are served here. An itsaplan store needs the tracker key, and the key moves behind the daemon in
 * S-006, so an itsaplan call is refused until then.
 *
 * Home: CKSTACK_DAEMON_HOME, default ~/.ckstack/store-daemon. It holds `token` (mode 600, created on first start) and
 * `config.json` (`port`, default 47964; 0 picks a free port and writes it back). A port in use ends the process with a
 * message that names the port. The daemon never picks another port.
 *
 * `--test-bind <address>` is for the access test only. It binds that address instead of 127.0.0.1.
 *
 * Run:  bun store-daemon.ts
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
/** A write's bound: from the moment it is queued, it has this long to wait and to finish. */
const WRITE_BOUND_MS = 30_000;
/** Every upstream call (to the tracker, from S-006 on) is aborted after this long. */
const UPSTREAM_TIMEOUT_MS = 20_000;
const MAX_BODY_BYTES = 1 << 20;
/** The JSON-RPC error code for a caller the daemon refuses (peer, Host, Origin or token). */
const CALLER_REFUSED = -32001;

type Id = string | number | null;
/** What the daemon needs of the listening server. */
type Listener = { readonly port: number | undefined; requestIP(req: Request): { address: string } | null };
type Config = { file: string; raw: Record<string, unknown>; port: number };

class RpcError extends Error {
  constructor(
    readonly code: number,
    message: string,
  ) {
    super(message);
  }
}

const plainObject = v.custom<Record<string, unknown>>(
  (input) => typeof input === "object" && input !== null && !Array.isArray(input),
  "expected an object",
);
const idSchema = v.union([v.string(), v.number()]);
const requestMessage = v.object({
  jsonrpc: v.literal("2.0"),
  id: idSchema,
  method: v.string(),
  params: v.optional(plainObject),
});
const notificationMessage = v.object({
  jsonrpc: v.literal("2.0"),
  method: v.string(),
  params: v.optional(plainObject),
});
const initializeParams = v.looseObject({ protocolVersion: v.string() });
const toolCallParams = v.looseObject({ name: v.string(), arguments: v.optional(plainObject) });
const configFile = v.looseObject({
  port: v.optional(v.pipe(v.number(), v.integer(), v.minValue(0), v.maxValue(65535)), DEFAULT_PORT),
});

/** The tools the daemon serves: those with an access entry. A tool with none is refused. */
const SERVED = new Map<string, StoreTool>(
  STORE_TOOLS.filter((tool) => tool.access === "read" || tool.access === "lead").map((tool): [string, StoreTool] => [
    tool.name,
    tool,
  ]),
);

function describeIssues(issues: readonly v.BaseIssue<unknown>[]): string {
  return issues
    .slice(0, 3)
    .map((issue) => {
      const where = (issue.path ?? []).map((item) => String(item.key)).join(".");
      return where ? `${where}: ${issue.message}` : issue.message;
    })
    .join("; ");
}

function check<S extends v.GenericSchema>(schema: S, input: unknown, what: string): v.InferOutput<S> {
  const result = v.safeParse(schema, input);
  if (!result.success) throw new RpcError(-32602, `invalid ${what}: ${describeIssues(result.issues)}`);
  return result.output;
}

function rpcError(status: number, id: Id, code: number, message: string, headers: Record<string, string> = {}): Response {
  return Response.json({ jsonrpc: "2.0", id, error: { code, message } }, { status, headers });
}

function refused(status: number, message: string, headers: Record<string, string> = {}): Response {
  return rpcError(status, null, CALLER_REFUSED, `refused: ${message}`, headers);
}

function isLoopback(address: string | undefined): boolean {
  if (!address) return false;
  const bare = address.startsWith("::ffff:") ? address.slice(7) : address;
  return bare === "::1" || /^127\.\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(bare);
}

function tokenMatches(header: string | null, token: string): boolean {
  const given = Buffer.from(header?.match(/^Bearer (.+)$/)?.[1] ?? "");
  const want = Buffer.from(token);
  return given.length === want.length && crypto.timingSafeEqual(given, want);
}

function readConfig(home: string): Config {
  const file = path.join(home, "config.json");
  const raw: unknown = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, "utf8")) : {};
  const parsed = v.safeParse(configFile, raw);
  if (!parsed.success) throw new Error(`${file}: ${describeIssues(parsed.issues)}`);
  return { file, raw: raw as Record<string, unknown>, port: parsed.output.port };
}

function writeConfig(config: Config, port: number): void {
  fs.writeFileSync(config.file, `${JSON.stringify({ ...config.raw, port }, null, 2)}\n`, { mode: 0o600 });
}

/** The owner's token: created on first start with an exclusive create that does not follow links, mode 600. */
function loadToken(home: string): string {
  const file = path.join(home, "token");
  if (!fs.existsSync(file)) {
    const fd = fs.openSync(
      file,
      fs.constants.O_WRONLY | fs.constants.O_CREAT | fs.constants.O_EXCL | fs.constants.O_NOFOLLOW,
      0o600,
    );
    fs.writeSync(fd, `${crypto.randomBytes(32).toString("hex")}\n`);
    fs.closeSync(fd);
  }
  const info = fs.lstatSync(file);
  if (!info.isFile()) throw new Error(`${file} must be a regular file, not a link`);
  if ((info.mode & 0o077) !== 0) throw new Error(`${file} must be mode 600`);
  const token = fs.readFileSync(file, "utf8").trim();
  if (!token) throw new Error(`${file} is empty`);
  return token;
}

/** The store a call names. Only files stores are served until S-006 moves the tracker key behind the daemon. */
function storeTarget(spec: { kind: string; dir?: string }): { dir: string; key: string } {
  if (spec.kind !== "files") {
    throw new RpcError(-32602, "only files stores are served until S-006 moves the tracker key behind the daemon");
  }
  if (!spec.dir) throw new RpcError(-32602, "a files store needs dir");
  const dir = path.resolve(spec.dir);
  return { dir, key: `files:${dir}` };
}

const opened = new Map<string, Promise<Store>>();
/** One open store per folder. A folder that does not hold a store is an error: the daemon does not create one. */
function openCached(target: { dir: string; key: string }): Promise<Store> {
  let pending = opened.get(target.key);
  if (!pending) {
    pending = (async () => {
      if (!filesStoreInitialised(target.dir)) {
        throw new StoreError(`no study store at ${target.dir}; the daemon does not create one`);
      }
      return openStore(
        { kind: "files", dir: target.dir },
        {
          ask: async () => {
            throw new StoreError(`no study store at ${target.dir}; the daemon does not create one`);
          },
        },
      );
    })();
    opened.set(target.key, pending);
    pending.catch(() => opened.delete(target.key));
  }
  return pending;
}

function bounded<T>(work: Promise<T>, ms: number, message: string): Promise<T> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const expired = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new Error(message)), ms);
  });
  return Promise.race([work, expired]).finally(() => clearTimeout(timer));
}

/** The tail of each store's write queue. It settles when the last queued write settles, or its bound passes. */
const writeQueues = new Map<string, Promise<void>>();

/** Runs a write after the earlier writes to the same store. A write that waited past its bound is not run. */
function queueWrite<T>(key: string, write: () => T | Promise<T>): Promise<T> {
  const deadline = Date.now() + WRITE_BOUND_MS;
  const ahead = writeQueues.get(key) ?? Promise.resolve();
  const done = ahead.then(() => {
    const left = deadline - Date.now();
    if (left <= 0) {
      throw new Error(`the write was not run: it waited ${WRITE_BOUND_MS / 1000} s for earlier writes to this store`);
    }
    return bounded(Promise.resolve().then(write), left, `the write did not finish within ${WRITE_BOUND_MS / 1000} s`);
  });
  writeQueues.set(
    key,
    done.then(
      () => undefined,
      () => undefined,
    ),
  );
  return done;
}

/** Every upstream call goes through this fetch, so none runs without an abort timeout. */
export function upstreamFetch(input: string | URL | Request, init: RequestInit = {}): Promise<Response> {
  const timeout = AbortSignal.timeout(UPSTREAM_TIMEOUT_MS);
  return fetch(input, { ...init, signal: init.signal ? AbortSignal.any([init.signal, timeout]) : timeout });
}

async function callTool(params: Record<string, unknown>): Promise<unknown> {
  const { name, arguments: given } = check(toolCallParams, params, "tools/call");
  const tool = SERVED.get(name);
  if (!tool) throw new RpcError(-32602, `unknown tool ${name}: it has no access entry, so the daemon refuses it`);
  const { store: spec, ...args } = check(tool.input, given ?? {}, `arguments of ${name}`) as {
    store: { kind: string; dir?: string };
  } & Record<string, unknown>;
  const target = storeTarget(spec);
  try {
    const store = await openCached(target);
    const value =
      tool.access === "lead"
        ? await queueWrite(target.key, () => tool.run(store, args))
        : await tool.run(store, args);
    return {
      content: [
        { type: "text", text: JSON.stringify(value) },
        { type: "text", text: `store: ${store.describe()}` },
      ],
    };
  } catch (error) {
    return { isError: true, content: [{ type: "text", text: (error as Error).message }] };
  }
}

async function dispatch(method: string, params: Record<string, unknown>): Promise<unknown> {
  switch (method) {
    case "initialize":
      check(initializeParams, params, "initialize params");
      return {
        protocolVersion: PROTOCOL_VERSION,
        capabilities: { tools: {} },
        serverInfo: { name: "study-store-daemon", version: "1" },
      };
    case "ping":
      return {};
    case "tools/list":
      return { tools: storeToolList.filter((entry) => SERVED.has(entry.name)) };
    case "tools/call":
      return callTool(params);
    default:
      throw new RpcError(-32601, `method not found: ${method}`);
  }
}

function idOf(raw: unknown): Id {
  if (typeof raw !== "object" || raw === null || !("id" in raw)) return null;
  const id = raw.id;
  return typeof id === "string" || typeof id === "number" ? id : null;
}

async function handleMessage(req: Request): Promise<Response> {
  const text = await req.text();
  if (Buffer.byteLength(text) > MAX_BODY_BYTES) return rpcError(413, null, -32600, "message too large");
  let raw: unknown;
  try {
    raw = JSON.parse(text);
  } catch {
    return rpcError(400, null, -32700, "parse error: the body is not JSON");
  }
  const isRequest = typeof raw === "object" && raw !== null && "id" in raw;
  const envelope = v.safeParse(isRequest ? requestMessage : notificationMessage, raw);
  if (!envelope.success) {
    return rpcError(200, idOf(raw), -32602, `invalid JSON-RPC message: ${describeIssues(envelope.issues)}`);
  }
  // A notification takes no reply.
  if (!isRequest) return new Response(null, { status: 202 });
  const { id, method, params } = envelope.output as {
    id: string | number;
    method: string;
    params?: Record<string, unknown>;
  };
  try {
    return Response.json({ jsonrpc: "2.0", id, result: await dispatch(method, params ?? {}) });
  } catch (error) {
    if (error instanceof RpcError) return rpcError(200, id, error.code, error.message);
    console.error(`store daemon: ${(error as Error).stack ?? error}`);
    return rpcError(500, id, -32603, "internal error");
  }
}

async function handle(req: Request, server: Listener, token: string): Promise<Response> {
  const peer = server.requestIP(req)?.address;
  if (!isLoopback(peer)) return refused(403, "the caller is not on loopback");
  const host = req.headers.get("host");
  if (host !== `127.0.0.1:${server.port}` && host !== `localhost:${server.port}`) {
    return refused(403, `the Host header must be 127.0.0.1:${server.port} or localhost:${server.port}`);
  }
  if (req.headers.has("origin")) return refused(403, "a request with an Origin header is not accepted");
  if (!tokenMatches(req.headers.get("authorization"), token)) {
    return refused(401, "the bearer token is missing or wrong", { "www-authenticate": "Bearer" });
  }
  if (new URL(req.url).pathname !== "/mcp") return rpcError(404, null, -32600, "not found: the daemon serves /mcp");
  if (req.method !== "POST") return rpcError(405, null, -32600, "only POST is served on /mcp", { allow: "POST" });
  const version = req.headers.get("mcp-protocol-version");
  if (version !== null && version !== PROTOCOL_VERSION) {
    return rpcError(
      400,
      null,
      -32600,
      `unsupported MCP-Protocol-Version ${version}; the daemon speaks ${PROTOCOL_VERSION}`,
    );
  }
  return handleMessage(req);
}

function listen(address: string, port: number, token: string) {
  try {
    return Bun.serve({ hostname: address, port, fetch: (req, server) => handle(req, server, token) });
  } catch (error) {
    if ((error as { code?: string }).code === "EADDRINUSE") {
      console.error(`store daemon: port ${port} is in use, so the daemon is exiting. It never picks another port.`);
      process.exit(1);
    }
    throw error;
  }
}

function testBindArg(argv: string[]): string | undefined {
  const at = argv.indexOf("--test-bind");
  if (at < 0) return undefined;
  const address = argv[at + 1];
  if (!address) throw new Error("--test-bind needs an address");
  return address;
}

function main(): void {
  const home = process.env.CKSTACK_DAEMON_HOME ?? path.join(os.homedir(), ".ckstack", "store-daemon");
  const testBind = testBindArg(process.argv.slice(2));
  fs.mkdirSync(home, { recursive: true, mode: 0o700 });
  const config = readConfig(home);
  const token = loadToken(home);
  const address = testBind ?? "127.0.0.1";
  const server = listen(address, config.port, token);
  if (config.port === 0 && server.port !== undefined) writeConfig(config, server.port);
  if (testBind) console.log(`TEST ONLY: bound to ${testBind}, not to loopback`);
  console.log(`store daemon listening on ${address}:${server.port} (home ${home})`);
  const stop = () => {
    server.stop(true);
    process.exit(0);
  };
  process.on("SIGINT", stop);
  process.on("SIGTERM", stop);
}

try {
  main();
} catch (error) {
  console.error(`store daemon: ${(error as Error).message}`);
  process.exit(1);
}
