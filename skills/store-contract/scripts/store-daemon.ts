#!/usr/bin/env bun
/**
 * The store daemon (S-004, FR-109; S-006, FR-108): the study store's tools over MCP (protocol 2025-03-26) on 127.0.0.1, and
 * each configured itsaplan project's tools over MCP at /itsaplan/<project>/mcp. A refused request runs nothing. Checked in
 * order: peer is loopback; Host is 127.0.0.1 or localhost with the port; no Origin header; bearer token is one of the two role
 * tokens, which gives the call its role (FR-118); the path is /mcp or a configured project's; POST; MCP-Protocol-Version, if
 * sent, is 2025-03-26. Every message and tool argument is checked with Valibot before it runs (-32602); a tool with no access
 * entry is refused. The role decides, not the access a call declares: a call that presents the worker token is refused a lead
 * tool, and a forwarded itsaplan tool that ITSAPLAN_ACCESS does not mark read, before anything runs (S-010, FR-115, FR-118). Writes (access
 * "lead") run in order per store, and a write and its wait share 30 s. A project's key is read from its key file at start and
 * kept here: it goes only to that project's origin, and never into a response or a log. A key file a caller names is not
 * read, and a caller's base must be the project's configured base. Home: CKSTACK_DAEMON_HOME (default
 * ~/.ckstack/store-daemon) holds `lead-token` and `worker-token` (mode 600; made at first start, and read on each request, so a
 * rotation takes effect at once), `token` (mode 600, kept equal to the lead token, so a lead registration is unchanged), and
 * `config.json` (`port`, default 47964; 0 picks a free port and writes
 * it back; `projects`: each project's `base` and `keyFile`; `leadTaskLimit`, default 4, the most tasks a lead runs at once). A port in use exits, naming it. `--test-bind <address>` (access
 * test only) binds that address.
 */
import { execFileSync } from "node:child_process";
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import * as v from "valibot";
import { createStore, filesStoreInitialised, openStore, StoreError, type Store } from "./study-store.js";
import { ITSAPLAN_ACCESS, STORE_TOOLS, callerAccess, storeToolList, workerRefusal, type CallerAccess, type StoreTool } from "./store-tools.js";
import { daemonHome, leadTaskLimit } from "./inbox.js";
import { forward, originOf, type Upstream } from "./itsaplan-mcp-bridge.js";
export const PROTOCOL_VERSION = "2025-03-26";
const DEFAULT_PORT = 47964;
const WRITE_BOUND_MS = 30_000;
const UPSTREAM_TIMEOUT_MS = 20_000;
const MAX_BODY_BYTES = 1 << 20;
const CALLER_REFUSED = -32001;
const INVALID_PARAMS = -32602;

type Id = string | number | null;
class RpcError extends Error { constructor(readonly code: number, message: string) { super(message); } }
/** The `store` a call names, as the caller sent it: untrusted, and checked by the tool's schema. */
type StoreSpec = { kind: "files" | "itsaplan"; dir?: string; project?: string; base?: string };

const plainObject = v.custom<Record<string, unknown>>((x) => typeof x === "object" && x !== null && !Array.isArray(x), "expected an object");
const idSchema = v.union([v.string(), v.number()]);
/** A request has an id; a notification has none. */
const envelope = v.object({ jsonrpc: v.literal("2.0"), id: v.optional(idSchema), method: v.string(), params: v.optional(plainObject) });
const initializeParams = v.looseObject({ protocolVersion: v.string() });
const toolCallParams = v.looseObject({ name: v.string(), arguments: v.optional(plainObject) });
const projectName = v.pipe(v.string(), v.regex(/^[A-Za-z0-9_-]+$/, "a project name holds letters, digits, - and _ only"));
/** The config: the port, and each itsaplan project's base origin and the file that holds its key. */
const configFile = v.looseObject({
  port: v.optional(v.pipe(v.number(), v.integer(), v.minValue(0), v.maxValue(65535)), DEFAULT_PORT),
  projects: v.optional(v.record(projectName, v.object({ base: v.pipe(v.string(), v.minLength(1)), keyFile: v.pipe(v.string(), v.minLength(1)) })), {}),
});
/** The tools served: those with a read or lead access entry. A tool with none is refused. */
const SERVED = new Map<string, StoreTool>(STORE_TOOLS.filter((t) => t.access === "read" || t.access === "lead").map((t): [string, StoreTool] => [t.name, t]));
/** An itsaplan project the daemon serves: its upstream (origin and key, kept here) and the store a call uses. */
interface Project { readonly upstream: Upstream; readonly store: Store }
let projects = new Map<string, Project>();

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

/** A role decides what a call may do (FR-118). Each role's token is in its own file. */
type Role = "lead" | "worker";
const ROLE_FILES: Record<Role, string> = { lead: "lead-token", worker: "worker-token" };
/** The lead token, kept equal to the lead token file, so a registration that names `token` is unchanged (FR-118). */
const LEAD_ALIAS = "token";

/**
 * The role whose token the header presents, or undefined. Both tokens are compared, so the time does not show which matched.
 * A token that matches both roles (two role files holding one value) gives no role: the call is refused, not given the lead's.
 */
function roleOf(header: string | null, tokens: Record<Role, string>): Role | undefined {
  const given = Buffer.from(header?.match(/^Bearer (.+)$/)?.[1] ?? "");
  const matched = (Object.keys(tokens) as Role[]).filter((role) => {
    const want = Buffer.from(tokens[role]);
    return given.length === want.length && crypto.timingSafeEqual(given, want);
  });
  return matched.length === 1 ? matched[0] : undefined;
}

function readConfig(home: string) {
  const file = path.join(home, "config.json");
  const raw = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, "utf8")) : {};
  const config = check(configFile, raw, `config ${file}`);
  return { file, raw, port: config.port, projects: config.projects };
}

const randomToken = (): string => crypto.randomBytes(32).toString("hex");

/**
 * Windows has no mode 600, so there the rule is read from the ACL: only the file's owner, SYSTEM and Administrators may have
 * access. Returns the first principal that breaks the rule, or null when the file is private. A failed icacls read throws,
 * which refuses the token (fail closed).
 */
function readAclBreach(file: string): string | null {
  const me = os.userInfo().username.toLowerCase();
  const allowed = (principal: string): boolean => {
    const p = principal.toLowerCase();
    return p === "nt authority\\system" || p === "builtin\\administrators" || p === me || p.endsWith(`\\${me}`);
  };
  const out = execFileSync("icacls.exe", [file], { encoding: "utf8" });
  let entries = 0;
  for (const line of out.split(/\r?\n/)) {
    const at = line.indexOf(":(");
    if (at < 0) continue; // the path line and the summary carry no access entry, but the first line starts with the path
    let principal = line.slice(0, at);
    if (principal.toLowerCase().startsWith(file.toLowerCase())) principal = principal.slice(file.length);
    principal = principal.trim();
    if (!principal) continue;
    entries += 1;
    if (!allowed(principal)) return principal;
  }
  if (entries === 0) throw new Error(`${file}: icacls listed no access entries, so its ACL cannot be checked`);
  return null;
}

/** ACL verdicts per file, kept 60 seconds: roleTokens reads on every request, and icacls is a process spawn. A loosened ACL is seen within a minute. */
const ACL_TTL_MS = 60_000;
const aclSeen = new Map<string, { at: number; breach: string | null }>();
function windowsAclBreach(file: string): string | null {
  const key = path.resolve(file);
  const seen = aclSeen.get(key);
  if (seen && Date.now() - seen.at < ACL_TTL_MS) return seen.breach;
  let breach: string | null;
  try {
    breach = readAclBreach(key);
  } catch (err) {
    throw new Error(`${file}: its ACL cannot be read (${(err as Error).message.split("\n")[0]})`);
  }
  aclSeen.set(key, { at: Date.now(), breach });
  return breach;
}

/** A token file: a regular file, private to its owner (mode 600, or on Windows an owner-only ACL), holding one non-empty token. An error names the file and the rule, never the token. */
function readSecret(file: string): string {
  const info = fs.lstatSync(file);
  if (!info.isFile()) throw new Error(`${file} must be a regular file, not a link`);
  if (process.platform === "win32") {
    const breach = windowsAclBreach(file);
    if (breach !== null) throw new Error(`${file} must be readable only by its owner; its ACL grants ${breach}`);
  } else if ((info.mode & 0o077) !== 0) {
    throw new Error(`${file} must be mode 600`);
  }
  const token = fs.readFileSync(file, "utf8").trim();
  if (!token) throw new Error(`${file} is empty`);
  return token;
}

/** Writes a token to a new mode 600 file and renames it over `file`, so a reader sees the old token or the new one, never part of one. */
function writeToken(file: string, token: string): void {
  const temp = `${file}.${crypto.randomBytes(6).toString("hex")}.tmp`;
  fs.writeFileSync(temp, `${token}\n`, { mode: 0o600, flag: "wx" });
  fs.renameSync(temp, file);
}

function holds(file: string, token: string): boolean {
  try {
    return readSecret(file) === token;
  } catch {
    return false;
  }
}

/**
 * At start, each role's token file exists, or is made here (FR-118). When the lead token file is first made, it takes the
 * value of an existing `token` file, so a daemon upgraded from one token keeps the registrations that name it. `token` is
 * then kept equal to the lead token.
 */
function ensureTokens(home: string): void {
  const lead = path.join(home, ROLE_FILES.lead);
  if (!fs.existsSync(lead)) {
    const legacy = path.join(home, LEAD_ALIAS);
    writeToken(lead, fs.existsSync(legacy) ? readSecret(legacy) : randomToken());
  }
  const worker = path.join(home, ROLE_FILES.worker);
  if (!fs.existsSync(worker)) writeToken(worker, randomToken());
  const leadToken = readSecret(lead);
  readSecret(worker); // a worker token file that is not mode 600 stops the daemon at start
  if (!holds(path.join(home, LEAD_ALIAS), leadToken)) writeToken(path.join(home, LEAD_ALIAS), leadToken);
}

/** Both role tokens, read from their files now. A rotation is seen on the next request, so a replaced token is refused from then on. */
function roleTokens(home: string): Record<Role, string> {
  return { lead: readSecret(path.join(home, ROLE_FILES.lead)), worker: readSecret(path.join(home, ROLE_FILES.worker)) };
}

/** `rotate lead|worker`: replaces one role's token and leaves the other alone. Rotating the lead also rewrites `token`. Prints the file, never a token. */
function rotate(home: string, role: Role): void {
  const file = path.join(home, ROLE_FILES[role]);
  if (!fs.existsSync(file)) throw new Error(`there is no ${ROLE_FILES[role]} in ${home}: start the daemon once to make the tokens`);
  const token = randomToken();
  writeToken(file, token);
  if (role === "lead") writeToken(path.join(home, LEAD_ALIAS), token);
  console.log(`rotated the ${role} token in ${file}; the old one is refused from the next request`);
}

/** Each project's key is read from its key file once, at start. A key file that cannot be read stops the daemon, and the message names the project and the reason only. */
function loadProjects(configured: Record<string, { base: string; keyFile: string }>): Map<string, Project> {
  const loaded = new Map<string, Project>();
  for (const [project, entry] of Object.entries(configured)) {
    let key: string;
    try {
      key = fs.readFileSync(entry.keyFile, "utf8").trim();
    } catch (error) {
      throw new Error(`cannot read the key file of project ${project}: ${(error as NodeJS.ErrnoException).code ?? (error as Error).message}`);
    }
    if (!key) throw new Error(`the key file of project ${project} is empty`);
    const upstream: Upstream = { origin: originOf(entry.base), key, fetch: upstreamFetch as typeof fetch };
    loaded.set(project, { upstream, store: createStore({ kind: "itsaplan", base: upstream.origin, scope: project, key, fetchImpl: upstream.fetch }) });
  }
  return loaded;
}

function storeDir(spec: StoreSpec): string {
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

/** The store a call names, and the queue its writes run in. An itsaplan store is a configured project: the daemon's key and base are used, and a base the caller gives must be that configured base. Both refusals come before any upstream request. */
async function storeOf(spec: StoreSpec): Promise<{ queue: string; store: Store }> {
  if (spec.kind === "files") {
    const dir = storeDir(spec);
    return { queue: dir, store: await openCached(dir) };
  }
  if (!spec.project) throw new RpcError(INVALID_PARAMS, "refused: an itsaplan store needs a project");
  const configured = projects.get(spec.project);
  if (!configured) throw new RpcError(INVALID_PARAMS, `refused: project ${spec.project} is not in the daemon's config`);
  if (spec.base !== undefined && originOf(spec.base) !== configured.upstream.origin) throw new RpcError(INVALID_PARAMS, `refused: the base is not the one configured for project ${spec.project}`);
  return { queue: `itsaplan:${spec.project}`, store: configured.store };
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

async function callTool(params: Record<string, unknown>, role: Role): Promise<unknown> {
  const { name, arguments: given } = check(toolCallParams, params, "tools/call");
  const tool = SERVED.get(name);
  if (!tool) throw new RpcError(INVALID_PARAMS, `unknown tool ${name}: it has no access entry, so it is refused`);
  // The access a call declares is checked by its schema and then not used: the token's role decides (FR-118).
  const { store: spec, access: _declared, ...args } = check(tool.input, given ?? {}, `arguments of ${name}`) as { store: StoreSpec; access?: CallerAccess } & Record<string, unknown>;
  if (role === "worker" && tool.access === "lead") throw new RpcError(CALLER_REFUSED, workerRefusal(name)); // before any code runs (S-010, FR-115)
  try {
    const { queue, store } = await storeOf(spec);
    const value = tool.access === "lead" ? await queueWrite(queue, () => tool.run(store, args)) : await tool.run(store, args);
    return { content: [{ type: "text", text: JSON.stringify(value) }, { type: "text", text: `store: ${store.describe()}` }] };
  } catch (error) {
    if (error instanceof RpcError) throw error; // an invalid call stays a JSON-RPC error, as before
    return { isError: true, content: [{ type: "text", text: (error as Error).message }] };
  }
}

async function dispatch(method: string, params: Record<string, unknown>, role: Role): Promise<unknown> {
  switch (method) {
    case "initialize":
      check(initializeParams, params, "initialize params");
      return { protocolVersion: PROTOCOL_VERSION, capabilities: { tools: {} }, serverInfo: { name: "study-store-daemon", version: "1" } };
    case "ping": return {};
    case "tools/list": return { tools: storeToolList.filter((t) => SERVED.has(t.name)) };
    case "tools/call": return callTool(params, role);
    default: throw new RpcError(-32601, `method not found: ${method}`);
  }
}

function idOf(raw: unknown): Id {
  const id = (raw as { id?: unknown } | null)?.id;
  return typeof id === "string" || typeof id === "number" ? id : null;
}

/** The request body as one JSON value, or the refusal to send back. */
async function bodyOf(req: Request): Promise<{ raw: unknown } | { refusal: Response }> {
  const text = await req.text();
  if (Buffer.byteLength(text) > MAX_BODY_BYTES) return { refusal: rpcError(413, null, -32600, "message too large") };
  try { return { raw: JSON.parse(text) }; } catch { return { refusal: rpcError(400, null, -32700, "parse error: the body is not JSON") }; }
}

async function handleMessage(req: Request, role: Role): Promise<Response> {
  const body = await bodyOf(req);
  if ("refusal" in body) return body.refusal;
  const raw = body.raw;
  const id = idOf(raw);
  const isRequest = typeof raw === "object" && raw !== null && "id" in raw;
  try {
    const message = check(envelope, raw, "JSON-RPC message");
    if (!isRequest) return new Response(null, { status: 202 }); // a notification takes no reply
    return Response.json({ jsonrpc: "2.0", id, result: await dispatch(message.method, message.params ?? {}, role) });
  } catch (error) {
    if (error instanceof RpcError) return rpcError(200, id, error.code, error.message);
    console.error(`store daemon: ${(error as Error).stack ?? error}`);
    return rpcError(500, id, -32603, "internal error");
  }
}

/**
 * A forwarded call (S-010, FR-115, FR-118): a call that presents the worker token may call only a tool ITSAPLAN_ACCESS marks
 * read, and none is so marked, so a worker's tools/call is refused before upstream sees it. A declared access argument is
 * checked and then taken out, so upstream gets the call as an existing caller sends it. A message that is not a tools/call,
 * and a tools/call with no access argument, is forwarded unchanged, as before (FR-116).
 */
function proxied(message: Record<string, unknown>, role: Role): Record<string, unknown> {
  if (message.method !== "tools/call") return message;
  const params = (message.params ?? {}) as Record<string, unknown>;
  if (role === "worker") {
    const { name } = check(toolCallParams, params, "tools/call");
    if (ITSAPLAN_ACCESS.get(name) !== "read") throw new RpcError(CALLER_REFUSED, workerRefusal(name));
  }
  const given = params.arguments as Record<string, unknown> | undefined;
  if (typeof given !== "object" || given === null || !("access" in given)) return message;
  check(callerAccess, given.access, "access");
  const { access: _declared, ...args } = given;
  return { ...message, params: { ...params, arguments: args } };
}

/** The itsaplan route: the message goes to the project's endpoint with the daemon's key, and its reply comes back. */
async function handleUpstream(req: Request, project: Project, role: Role): Promise<Response> {
  const body = await bodyOf(req);
  if ("refusal" in body) return body.refusal;
  try {
    check(envelope, body.raw, "JSON-RPC message");
    const reply = await forward(project.upstream, proxied(body.raw as Record<string, unknown>, role));
    return reply === null ? new Response(null, { status: 202 }) : Response.json(reply);
  } catch (error) {
    if (error instanceof RpcError) return rpcError(200, idOf(body.raw), error.code, error.message);
    console.error(`store daemon: ${(error as Error).stack ?? error}`);
    return rpcError(500, idOf(body.raw), -32603, "internal error");
  }
}

async function handle(req: Request, server: { port: number | undefined; requestIP(r: Request): { address: string } | null }, home: string) {
  if (!isLoopback(server.requestIP(req)?.address)) return refused(403, "the caller is not on loopback");
  const host = req.headers.get("host");
  if (host !== `127.0.0.1:${server.port}` && host !== `localhost:${server.port}`) return refused(403, `the Host header must be 127.0.0.1:${server.port} or localhost:${server.port}`);
  if (req.headers.has("origin")) return refused(403, "a request with an Origin header is not accepted");
  let tokens: Record<Role, string>;
  try {
    tokens = roleTokens(home); // read on each request, so a rotation takes effect at once
  } catch (error) {
    console.error(`store daemon: ${(error as Error).message}`);
    return rpcError(500, null, -32603, "internal error: the role token files cannot be read");
  }
  const role = roleOf(req.headers.get("authorization"), tokens);
  if (!role) return refused(401, "the bearer token is missing, wrong, or issued to no role", { "www-authenticate": "Bearer" });
  const { pathname } = new URL(req.url);
  const project = /^\/itsaplan\/([^/]+)\/mcp$/.exec(pathname)?.[1];
  if (pathname !== "/mcp" && project === undefined) return rpcError(404, null, -32600, "not found: the daemon serves /mcp and /itsaplan/<project>/mcp");
  if (project !== undefined && !projects.has(project)) return rpcError(404, null, -32600, `not found: no itsaplan project ${project} in the daemon's config`);
  if (req.method !== "POST") return rpcError(405, null, -32600, "only POST is served on /mcp", { allow: "POST" });
  const version = req.headers.get("mcp-protocol-version");
  if (version !== null && version !== PROTOCOL_VERSION) return rpcError(400, null, -32600, `unsupported MCP-Protocol-Version ${version}; the daemon speaks ${PROTOCOL_VERSION}`);
  const configured = project === undefined ? undefined : projects.get(project);
  return configured ? handleUpstream(req, configured, role) : handleMessage(req, role);
}

function listen(address: string, port: number, home: string) {
  try {
    // inbox_wait holds its reply for up to 45 s, so the idle timeout is the longest Bun allows (its default is 10 s).
    return Bun.serve({ hostname: address, port, idleTimeout: 255, fetch: (req, server) => handle(req, server, home) });
  } catch (error) {
    if ((error as { code?: string }).code !== "EADDRINUSE") throw error;
    console.error(`store daemon: port ${port} is in use, so the daemon is exiting. It never picks another port.`);
    process.exit(1);
  }
}

function main(): void {
  const home = daemonHome();
  if (process.argv[2] === "rotate") {
    const role = process.argv[3];
    if (role !== "lead" && role !== "worker") throw new Error("usage: store-daemon.ts rotate lead|worker");
    rotate(home, role);
    return;
  }
  const at = process.argv.indexOf("--test-bind");
  const testBind = at < 0 ? undefined : process.argv[at + 1];
  if (at >= 0 && !testBind) throw new Error("--test-bind needs an address");
  fs.mkdirSync(home, { recursive: true, mode: 0o700 });
  const config = readConfig(home);
  leadTaskLimit(); // a bad leadTaskLimit stops the daemon at start, as a bad port does
  projects = loadProjects(config.projects);
  ensureTokens(home);
  const address = testBind ?? "127.0.0.1";
  const server = listen(address, config.port, home);
  if (config.port === 0 && server.port !== undefined) {
    fs.writeFileSync(config.file, `${JSON.stringify({ ...config.raw, port: server.port }, null, 2)}\n`, { mode: 0o600 });
  }
  if (testBind) console.log(`TEST ONLY: bound to ${testBind}, not to loopback`);
  console.log(`store daemon listening on ${address}:${server.port} (home ${home})`);
}
try { main(); } catch (error) { console.error(`store daemon: ${(error as Error).message}`); process.exit(1); }
