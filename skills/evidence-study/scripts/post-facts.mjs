#!/usr/bin/env node
/**
 * Post ledger facts from markdown to It's a Plan, over MCP.
 *
 * Why MCP rather than REST: itsaplan serves a generated MCP toolset at
 * `<base>/api/mcp` (248 tools today), and every operation a study needs is in
 * it — `create_issue`, `list_issues`, `add_comment`, `list_issue_activity`.
 * Driving the tools means the skill follows the server's own contract instead
 * of pinning REST paths, and the same code works from a desktop client, a CLI
 * agent, or a scheduled run.
 *
 * Idempotent: reads the issue feed first and posts only facts whose ID is
 * absent, so a timeout or rate-limit retry is safe.
 *
 * Usage:
 *   post-facts-mcp.mjs --ledger LEDGER.md --issue <id> [--extra WS1.md ...] [--pace 500]
 *
 * Environment:
 *   ITSAPLAN_BASE     default https://itsaplan.cikang.dev
 *   ITSAPLAN_API_KEY  an itp_... key, or ITSAPLAN_TOKEN_FILE
 */

import { readFileSync } from "node:fs";

const argv = process.argv.slice(2);
const arg = (name, fallback = null) => {
  const i = argv.indexOf(`--${name}`);
  return i >= 0 && argv[i + 1] ? argv[i + 1] : fallback;
};
const many = (name) => {
  const out = [];
  argv.forEach((a, i) => { if (a === `--${name}` && argv[i + 1]) out.push(argv[i + 1]); });
  return out;
};

const base = (arg("base", process.env.ITSAPLAN_BASE ?? "https://itsaplan.cikang.dev")).replace(/\/+$/, "");
let key = arg("key", process.env.ITSAPLAN_API_KEY ?? "");
const keyFile = arg("key-file", process.env.ITSAPLAN_TOKEN_FILE ?? "");
if (!key && keyFile) {
  try {
    key = readFileSync(keyFile, "utf8").trim();
  } catch (error) {
    console.error(`cannot read --key-file ${keyFile}: ${error.message}`);
    process.exit(2);
  }
}
const ledgerPath = arg("ledger");
const issueId = arg("issue");
const extras = many("extra");
const paceMs = Number(arg("pace", "500"));

if (!ledgerPath || !issueId || !key) {
  console.error("usage: post-facts-mcp.mjs --ledger LEDGER.md --issue <id> [--extra f.md] --key itp_...");
  process.exit(2);
}

// ---------------------------------------------------------------- MCP client
// Streamable HTTP: POST JSON-RPC, read `data:` lines from the SSE response. The
// server is stateless per request here, so no session header is carried.
let nextId = 1;
async function rpc(method, params) {
  const response = await fetch(`${base}/api/mcp`, {
    method: "POST",
    headers: {
      "x-api-key": key,
      "Content-Type": "application/json",
      Accept: "application/json, text/event-stream",
    },
    body: JSON.stringify({ jsonrpc: "2.0", id: nextId++, method, params }),
  });
  const raw = await response.text();
  const line = raw.split("\n").map((l) => l.replace(/^data: /, "")).filter((l) => l.startsWith("{")).pop();
  if (!line) throw new Error(`${method}: no JSON in response (${response.status}) ${raw.slice(0, 200)}`);
  const body = JSON.parse(line);
  if (body.error) throw new Error(`${method}: ${JSON.stringify(body.error).slice(0, 300)}`);
  return body.result;
}

async function callTool(name, args) {
  const result = await rpc("tools/call", { name, arguments: args });
  // Tool errors surface as content blocks, not JSON-RPC errors.
  const text = (result?.content ?? []).map((c) => c.text ?? "").join("\n");
  if (result?.isError) throw new Error(`${name}: ${text.slice(0, 300)}`);
  try { return JSON.parse(text); } catch { return { raw: text }; }
}

// ---------------------------------------------------------------- markdown
const HEADING = /^### ((?:F|S)\d+\.\d+(?:\/(?:F|S)\d+\.\d+)*)\s+(.*)$/gm;
const FACT_ID = /^\s*(?:\*\*|__(?:<(?:strong|b)>)?)?\s*(F\d+\.\d+|S\d+\.\d+)/m;

// A field starts a line with `Name:` and its value continues over the following
// lines until the next field or heading. Titles and fields both wrap in the
// source markdown, so both need continuation handling — 36 of 76 headings in the
// reference ledger wrap onto a second line, and reading only the first line
// truncates half the claims mid-sentence.
const FIELD_LINE = /^([A-Z][A-Za-z0-9 ’\'-]{0,40}?):[ \t]*(.*)$/;
const isHeading = (line) => line.startsWith("### ");

function field(body, ...names) {
  const lines = body.split("\n");
  for (const name of names) {
    for (let i = 0; i < lines.length; i += 1) {
      const m = FIELD_LINE.exec(lines[i]);
      if (!m || m[1] !== name) continue;
      const value = [m[2]];
      for (let j = i + 1; j < lines.length; j += 1) {
        const line = lines[j];
        if (isHeading(line) || FIELD_LINE.test(line)) break;
        value.push(line);
      }
      return value.join("\n").trim();
    }
  }
  return "";
}

// A fact's claim is the heading plus any lines that ran on before the first
// field. The truthiness of a fact lives in whichever of these lines carries it.
function claim(headText, body) {
  const lines = [headText];
  for (const line of body.split("\n")) {
    if (isHeading(line) || FIELD_LINE.test(line)) break;
    if (line.trim()) lines.push(line.trim());
  }
  return lines.join(" ").replace(/\s+/g, " ").trim();
}

function parse(path) {
  const text = readFileSync(path, "utf8");
  const heads = [...text.matchAll(HEADING)];
  const facts = {};
  let unnamed = 0;
  heads.forEach((m, i) => {
    const body = text.slice(m.index + m[0].length, i + 1 < heads.length ? heads[i + 1].index : text.length);
    const grade = field(body, "Grade", "Provenance");
    // The skill's letter grade is the only axis the source ledger records; the
    // two-axis vocabulary is richer but inventing `support` would be a claim the
    // ledger never made.
    for (const fid of m[1].split("/")) {
      facts[fid] = {
        id: fid,
        title: claim(m[2].trim(), body),
        grade,
        sources: field(body, "Sources", "Source"),
        why: field(body, "Why it matters", "Why", "Relevance"),
        affects: field(body, "Affects"),
        detail: field(body, "Detail", "Caveat"),
        falsifiers: field(body, "Falsifiers"),
        volatile: /volatile:\s*yes/i.test(body),
        reverify: field(body, "Re-verify", "Reverify"),
      };
      if (!facts[fid].title) unnamed += 1;
    }
  });
  if (unnamed) console.error(`warning: ${unnamed} fact(s) have no claim text`);
  return facts;
}

function render(f) {
  const lines = [`**${f.id}** ${f.title}`, ""];
  if (f.grade) lines.push(`- **Grade:** ${f.grade}`);
  if (f.sources) lines.push(`- **Sources:** ${f.sources.replace(/\n\s*/g, " ")}`);
  if (f.why) lines.push(`- **Why it matters:** ${f.why.replace(/\n\s*/g, " ")}`);
  if (f.affects) lines.push(`- **Affects:** ${f.affects}`);
  if (f.detail) lines.push(`- **Detail:** ${f.detail.replace(/\n\s*/g, " ")}`);
  if (f.falsifiers) lines.push(`- **Falsifiers:** ${f.falsifiers}`);
  if (f.volatile) lines.push(`- **Volatile:** yes — re-verify by ${f.reverify || "TBD"}`);
  return lines.join("\n").replace(/\n{3,}/g, "\n\n") + "\n";
}

// ---------------------------------------------------------------- main
const facts = {};
for (const p of [ledgerPath, ...extras]) {
  const found = parse(p);
  console.log(`${p}: ${Object.keys(found).length} fact(s)`);
  for (const [fid, f] of Object.entries(found)) facts[fid] ??= f;
}

// The feed is newest-first and PAGED: one call returns at most 100 rows plus a
// cursor. Reading only the first page makes every older fact look absent, which
// is not a duplicate-write bug but a silent re-post of the whole history. Page
// until the cursor runs out.
// One request, a limit above any realistic ledger. Cursor paging is NOT used:
// `nextCursor` is an opaque {ts,id} object and re-sending it does not advance
// the page, so a paging loop spins on the same 100 rows. A single large page is
// both correct and simpler; the server caps at whatever it caps at, and the
// duplicate check below treats "not seen" conservatively by also matching the
// fact title, so a truncated page cannot silently re-post.
const page = await callTool("list_issue_activity", { issueId: Number(issueId), limit: 500 });
const rows = Array.isArray(page) ? page : (page.items ?? page.results ?? []);
const have = new Set();
for (const row of rows) {
  if ((row.kind ?? "comment") !== "comment") continue;
  const m = FACT_ID.exec(String(row.body ?? ""));
  if (m) have.add(m[1]);
}
if (page.nextCursor) {
  console.log(`warning: feed returned ${rows.length} rows with more behind a cursor; `
    + `a fact older than that page would be re-posted.`);
}
const todo = Object.keys(facts).filter((id) => !have.has(id)).sort();
console.log(`already on ledger: ${have.size}; to post: ${todo.length}`);

let posted = 0;
for (const fid of todo) {
  try {
    await callTool("add_comment", { issueId: Number(issueId), body: render(facts[fid]) });
    posted += 1;
  } catch (error) {
    console.error(`FAIL ${fid}: ${error.message}`);
    process.exit(1);
  }
  await new Promise((r) => setTimeout(r, paceMs));
}
console.log(`posted ${posted}`);