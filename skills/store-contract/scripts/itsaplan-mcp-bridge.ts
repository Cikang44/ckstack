#!/usr/bin/env bun
/**
 * A stdio MCP bridge to itsaplan's remote MCP endpoint (`<base>/api/mcp`, JSON-RPC over HTTP POST).
 * It lets a stdio-only host (T3 Code) reach the 248 itsaplan tools without a key in its config.
 *
 *   bun itsaplan-mcp-bridge.ts --base <origin> --key-file <path>
 *
 * The key is read once, from the file, at startup. It is sent only as the `x-api-key` header to the
 * origin, and is never printed, logged or echoed back to the host. Each line on stdin is one JSON-RPC
 * message; each response (JSON, or the `data:` lines of an SSE body) is written to stdout as one line.
 * A failed POST answers a request with a JSON-RPC error so the host does not wait forever.
 */
import fs from "node:fs";
import readline from "node:readline";

const args = process.argv.slice(2);
const arg = (name: string, fallback: string): string => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 && args[i + 1] !== undefined ? args[i + 1] : fallback;
};

const base = arg("base", "").replace(/\/+$/, "");
const keyFile = arg("key-file", "");

function fail(message: string): never {
  process.stderr.write(`itsaplan-mcp-bridge: ${message}\n`);
  process.exit(2);
}

if (!base) fail("missing --base <origin>");
if (!keyFile) fail("missing --key-file <path>");
let key: string;
try {
  key = fs.readFileSync(keyFile, "utf8").trim();
} catch (error) {
  fail(`cannot read the key file: ${(error as NodeJS.ErrnoException).code ?? (error as Error).message}`);
}
if (!key) fail("the key file is empty");

const endpoint = `${base}/api/mcp`;

const write = (message: unknown) => process.stdout.write(`${JSON.stringify(message)}\n`);

// Turn one HTTP response into the JSON-RPC messages it carries.
async function messagesFrom(response: Response): Promise<any[]> {
  if (response.status === 202 || response.status === 204) return [];
  const text = await response.text();
  if (!text.trim()) return [];
  const type = response.headers.get("content-type") ?? "";
  if (type.includes("text/event-stream")) {
    return text
      .split("\n")
      .filter((line) => line.startsWith("data:"))
      .map((line) => line.slice(5).trim())
      .filter(Boolean)
      .map((json) => JSON.parse(json));
  }
  return [JSON.parse(text)];
}

async function forward(line: string): Promise<void> {
  let message: any;
  try {
    message = JSON.parse(line);
  } catch {
    write({ jsonrpc: "2.0", id: null, error: { code: -32700, message: "parse error" } });
    return;
  }
  try {
    const response = await fetch(endpoint, {
      method: "POST",
      headers: {
        "x-api-key": key,
        "Content-Type": "application/json",
        Accept: "application/json, text/event-stream",
      },
      body: JSON.stringify(message),
    });
    if (!response.ok) {
      if (message.id !== undefined) {
        write({ jsonrpc: "2.0", id: message.id, error: { code: -32000, message: `itsaplan answered HTTP ${response.status}` } });
      }
      return;
    }
    for (const reply of await messagesFrom(response)) write(reply);
  } catch (error) {
    if (message.id !== undefined) {
      const { code, name } = error as NodeJS.ErrnoException;
      write({ jsonrpc: "2.0", id: message.id, error: { code: -32000, message: `itsaplan unreachable: ${code ?? name}` } });
    }
  }
}

// Requests run one after another, in the order the host sent them, so `initialize` always answers first.
const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
let queue: Promise<void> = Promise.resolve();
rl.on("line", (line) => {
  if (!line.trim()) return;
  queue = queue.then(() => forward(line));
});
rl.on("close", () => {
  queue.then(() => process.exit(0));
});
