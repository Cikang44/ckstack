#!/usr/bin/env bun
/**
 * The study store as an MCP server over stdio (JSON-RPC 2.0): a shim in front of the store daemon (S-005, FR-105).
 * It opens no store and reads no key. Each line is checked with the Valibot schemas the daemon uses (store-tools.ts),
 * then sent to the daemon as one POST /mcp with the bearer token of its token file, and the daemon's reply is written back as
 * one line. The daemon's home is CKSTACK_DAEMON_HOME (default ~/.ckstack/store-daemon): config.json gives the port. The token
 * file is `--token-file <path>` from the registration (FR-118): a lead registration names the lead token file, a worker
 * registration the worker token file. Without the flag it is the home's `token` file, which holds the lead token. The port
 * and the token are read on each request, so a daemon started after this shim is still found, and a rotated token is used
 * at once. The shim sends only the token it was given; the daemon decides the role from that token.
 *
 * The shim answers `initialize` itself, as "study-store", because the daemon refuses an initialize with no protocol
 * version. A call with no usable store is a tool error that says how to choose one, as before. Any other argument that
 * fails its schema is refused with -32602, as the daemon refuses it. A daemon that cannot be reached is an error that
 * names its home and the command that starts it.
 */
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import readline from "node:readline";
import * as v from "valibot";
import { STORE_TOOLS, type Args } from "./store-tools.js";

const PROTOCOL_VERSION = "2025-03-26"; // the version the daemon speaks (store-daemon.ts)
const DEFAULT_PORT = 47964; // the daemon's default port (store-daemon.ts)
const FORWARD_TIMEOUT_MS = 60_000; // longer than the daemon's 30 s write bound
const PARSE_ERROR = -32700;
const INVALID_PARAMS = -32602;
const DAEMON_UNREACHABLE = -32000;
const STORE_HINT = "choose a store for this call: store {kind:'files', dir} or {kind:'itsaplan', project, base}";
const home = process.env.CKSTACK_DAEMON_HOME ?? path.join(os.homedir(), ".ckstack", "store-daemon");
const startCommand = `CKSTACK_DAEMON_HOME=${home} bun ${path.join(import.meta.dir, "store-daemon.ts")}`;
/** The token file this registration names (`--token-file <path>`), or the home's `token` file (the lead token) when none is named. */
const tokenFile = (() => {
  const at = process.argv.indexOf("--token-file");
  if (at < 0) return path.join(home, "token");
  const given = process.argv[at + 1];
  if (!given) {
    process.stderr.write("store shim: --token-file needs a path\n");
    process.exit(1);
  }
  return path.resolve(given);
})();

const idSchema = v.union([v.string(), v.number()]);
/** The envelope the daemon checks: a request has an id, a notification has none. */
const envelope = v.object({ jsonrpc: v.literal("2.0"), id: v.optional(idSchema), method: v.string(), params: v.optional(v.record(v.string(), v.unknown())) });
const callParams = v.looseObject({ name: v.string(), arguments: v.optional(v.record(v.string(), v.unknown())) });
const configFile = v.looseObject({ port: v.optional(v.pipe(v.number(), v.integer(), v.minValue(0), v.maxValue(65535)), DEFAULT_PORT) });
const tools = new Map(STORE_TOOLS.map((tool) => [tool.name, tool]));

type Reply = Record<string, unknown>;
class ShimError extends Error { constructor(readonly code: number, message: string) { super(message); } }

function issues(result: { issues: readonly v.BaseIssue<unknown>[] }): string {
  return result.issues.slice(0, 3).map((i) => [(i.path ?? []).map((p) => String(p.key)).join("."), i.message].filter(Boolean).join(": ")).join("; ");
}

const unreachable = (reason: string) =>
  new ShimError(DAEMON_UNREACHABLE, `the store daemon is not reachable: ${reason}. Its home is ${home}; start it with: ${startCommand}`);

/** The daemon's port and this registration's token, read now. Nothing is cached, so a daemon started later is found. */
function daemonAt(): { port: number; token: string } {
  const configPath = path.join(home, "config.json");
  const config = v.safeParse(configFile, fs.existsSync(configPath) ? JSON.parse(fs.readFileSync(configPath, "utf8")) : {});
  if (!config.success) throw new ShimError(DAEMON_UNREACHABLE, `${configPath} is not a valid daemon config: ${issues(config)}`);
  if (!fs.existsSync(tokenFile)) throw unreachable(`there is no token file at ${tokenFile}`);
  return { port: config.output.port, token: fs.readFileSync(tokenFile, "utf8").trim() };
}

/** One POST /mcp with the owner's token. A notification is taken with a 202 and no body, so it has no reply. */
async function forward(request: unknown): Promise<Reply | undefined> {
  const { port, token } = daemonAt();
  let response: Response;
  try {
    response = await fetch(`http://127.0.0.1:${port}/mcp`, {
      method: "POST",
      headers: { "content-type": "application/json", accept: "application/json", authorization: `Bearer ${token}`, "mcp-protocol-version": PROTOCOL_VERSION },
      body: JSON.stringify(request),
      signal: AbortSignal.timeout(FORWARD_TIMEOUT_MS),
    });
  } catch (error) {
    throw unreachable(`nothing answered on 127.0.0.1:${port} (${(error as Error).message})`);
  }
  const text = await response.text();
  return text ? (JSON.parse(text) as Reply) : undefined;
}

function hasStore(args: Args): boolean {
  const store = args.store;
  return typeof store === "object" && store !== null && (store.kind === "files" || store.kind === "itsaplan");
}

/** The reply to one message: a result, a refusal (ShimError), or the daemon's answer. undefined for a notification. */
async function route(raw: unknown): Promise<Reply | undefined> {
  const message = v.safeParse(envelope, raw);
  if (!message.success) throw new ShimError(INVALID_PARAMS, `invalid JSON-RPC message: ${issues(message)}`);
  const { id, method, params = {} } = message.output;
  if (method === "initialize") {
    return { jsonrpc: "2.0", id, result: { protocolVersion: PROTOCOL_VERSION, capabilities: { tools: {} }, serverInfo: { name: "study-store", version: "2" } } };
  }
  if (method === "tools/call") {
    const call = v.safeParse(callParams, params);
    if (!call.success) throw new ShimError(INVALID_PARAMS, `invalid tools/call params: ${issues(call)}`);
    const tool = tools.get(call.output.name);
    if (!tool) throw new ShimError(INVALID_PARAMS, `unknown tool ${call.output.name}`);
    const args: Args = call.output.arguments ?? {};
    if (!hasStore(args)) return { jsonrpc: "2.0", id, result: { isError: true, content: [{ type: "text", text: STORE_HINT }] } };
    const checked = v.safeParse(tool.input, args);
    if (!checked.success) throw new ShimError(INVALID_PARAMS, `invalid arguments of ${tool.name}: ${issues(checked)}`);
  }
  const reply = await forward(raw);
  return reply === undefined ? undefined : { ...reply, id };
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
    const code = error instanceof ShimError ? error.code : DAEMON_UNREACHABLE;
    const message = (error as Error).message;
    if (!isRequest) {
      process.stderr.write(`store shim: ${message}\n`);
      return undefined;
    }
    return { jsonrpc: "2.0", id, error: { code, message } };
  }
}

const send = (reply: Reply) => process.stdout.write(`${JSON.stringify(reply)}\n`);
// One line at a time, in order: a request is sent only after the reply to the one before it, so a read sees every
// write sent before it, as it did when the shim opened the store itself. Two shims still run at once.
let inOrder: Promise<void> = Promise.resolve();
readline.createInterface({ input: process.stdin }).on("line", (line) => {
  if (!line.trim()) return;
  inOrder = inOrder
    .then(() => answer(line))
    .then((reply) => {
      if (reply) send(reply);
    })
    .catch((error) => {
      process.stderr.write(`store shim: ${(error as Error).message}\n`);
    });
});
