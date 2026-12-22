#!/usr/bin/env node
/**
 * Post ledger facts from a markdown ledger into a study store, through the store contract.
 *
 * Store-neutral: reads and writes go through skills/store-contract/scripts/study-store.ts (see skills/store-contract/references/store-contract.md).
 * `--store itsaplan` (default) posts comments to an It's a Plan issue; `--store files` appends to a
 * local ledger file. Idempotent: it reads the ledger first and posts only facts whose ID is absent,
 * so a timeout or rate-limit retry is safe. A ledger read that is not complete stops the run, because
 * facts already posted could then look missing and be posted twice.
 *
 * Usage:
 *   post-facts.js --ledger LEDGER.md --node <ledgerNodeId> [--extra WS1.md ...] [--pace 500]
 *                  [--store itsaplan --project <key> --base URL]
 *                  [--store files --store-dir DIR]
 *                  [--as-items]   (itsaplan only: each fact becomes a child item, each Cites key a relates link; FR-129)
 *
 * Exit: 0 posted; 1 a fact was refused (item mode), or the comment path stopped; 2 a usage or store error.
 * Environment: ITSAPLAN_BASE, ITSAPLAN_PROJECT. The store daemon's home is CKSTACK_DAEMON_HOME (default ~/.ckstack/store-daemon).
 */

import { existsSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { openStore, StoreError } from "../../store-contract/scripts/study-store.ts";
import { postFactItems } from "./fact-items.js";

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

const kind = arg("store");
if (kind !== "files" && kind !== "itsaplan") {
  console.error("choose a store: --store files --store-dir <folder>, or --store itsaplan --project <key> --base <url>");
  process.exit(2);
}
const asItems = argv.includes("--as-items");
if (asItems && kind !== "itsaplan") {
  console.error("--as-items needs --store itsaplan: a files store has no child items or links");
  process.exit(2);
}
const project = arg("project", process.env.ITSAPLAN_PROJECT ?? "");
const base = arg("base", process.env.ITSAPLAN_BASE ?? "");
if (kind === "itsaplan" && !base) {
  console.error("the itsaplan store needs --base <origin> or ITSAPLAN_BASE");
  process.exit(2);
}
const ledgerPath = arg("ledger");
const nodeId = arg("node") ?? arg("issue");
const extras = many("extra");
const paceMs = Number(arg("pace", "500"));

if (!ledgerPath || !nodeId) {
  console.error("usage: post-facts.js --ledger LEDGER.md --node <id> [--extra f.md] [--store itsaplan|files] ...");
  process.exit(2);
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
        cites: field(body, "Cites"),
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

// FR-108: the tracker is reached through the store daemon, which holds the key; this CLI reads none.
function daemonStore(project, base) {
  if (!project || !base) throw new StoreError("the itsaplan store needs a project and a base (the origin)");
  const home = process.env.CKSTACK_DAEMON_HOME ?? join(homedir(), ".ckstack", "store-daemon");
  const config = join(home, "config.json");
  const port = existsSync(config) ? (JSON.parse(readFileSync(config, "utf8")).port ?? 47964) : 47964;
  const tokenFile = join(home, "token");
  const token = existsSync(tokenFile) ? readFileSync(tokenFile, "utf8").trim() : "";
  const call = async (tool, args) => {
    const response = await fetch(`http://127.0.0.1:${port}/mcp`, {
      method: "POST",
      headers: { "content-type": "application/json", accept: "application/json", authorization: `Bearer ${token}` },
      body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: tool, arguments: { ...args, store: { kind: "itsaplan", project, base } } } }),
    }).catch((error) => {
      throw new StoreError(`the store daemon is not reachable on 127.0.0.1:${port}: ${error.message}; start it with bun skills/store-contract/scripts/store-daemon.ts`);
    });
    const reply = await response.json();
    if (reply.error) throw new StoreError(reply.error.message);
    if (reply.result.isError) throw new StoreError(reply.result.content[0].text);
    return JSON.parse(reply.result.content[0].text);
  };
  return {
    kind: "itsaplan",
    describe: () => `itsaplan project ${project}`,
    listNodes: (query = {}) => call("store_list_nodes", { ...query }),
    readNode: (id) => call("store_read_node", { id: String(id) }),
    listNotes: (nodeId) => call("store_list_notes", { nodeId: String(nodeId) }),
    appendNote: (nodeId, body, opts = {}) => call("store_append_note", { nodeId: String(nodeId), body, replyTo: opts.replyTo ?? null }),
    listDocuments: (query = {}) => call("store_list_documents", { ...query }),
    readDocument: (id) => call("store_read_document", { id: String(id) }),
    writeDocument: (id, text, version) => call("store_write_document", { id: String(id), text, version }),
    createChildNode: (parent, { title, body }) => call("store_create_node", { parent: String(parent), title, body }),
    linkNodes: (source, target) => call("store_link_nodes", { source: String(source), target: String(target) }),
  };
}

// ---------------------------------------------------------------- items (FR-129)
// A fact as postFactItems reads it. Cites is the Cites field's keys, separated by commas or spaces; empty when absent.
const toItemFact = (f) => ({
  id: f.id,
  claim: f.title,
  grade: f.grade,
  sources: f.sources,
  why: f.why,
  affects: f.affects,
  detail: f.detail,
  cites: f.cites.split(/[\s,]+/).filter(Boolean),
});

function printItems(result) {
  const list = (ids) => (ids.length ? `: ${ids.join(", ")}` : "");
  console.log(`created ${result.created.length}${list(result.created)}`);
  console.log(`resumed ${result.resumed.length}${list(result.resumed)}`);
  console.log(`linked ${result.linked.length}${list(result.linked.map((l) => `${l.id} -> ${l.cite}`))}`);
  console.log(`refused ${result.refused.length}`);
  for (const r of result.refused) console.log(`  ${r.reason}`);
}

// ---------------------------------------------------------------- main
let store;
try {
  store = kind === "files" ? await openStore({ kind, dir: arg("store-dir"), create: process.argv.includes("--create-store") }) : daemonStore(project, base);
} catch (error) {
  console.error(error.message);
  process.exit(2);
}
console.error(`store: ${store.describe()}`);

const facts = {};
for (const p of [ledgerPath, ...extras]) {
  const found = parse(p);
  console.log(`${p}: ${Object.keys(found).length} fact(s)`);
  for (const [fid, f] of Object.entries(found)) facts[fid] ??= f;
}

// FR-129: in item mode the daemon makes each item and each link; this command asks it for each operation and reads no key.
if (asItems) {
  const isFact = (id) => id.startsWith("F");
  const sources = Object.keys(facts).filter((id) => !isFact(id));
  if (sources.length) console.log(`skipped ${sources.join(", ")} (source entries: item mode posts facts only)`);
  let result;
  try {
    result = await postFactItems({ store, ledgerId: nodeId, facts: Object.values(facts).filter((f) => isFact(f.id)).map(toItemFact) });
  } catch (error) {
    console.error(error.message);
    process.exit(2);
  }
  printItems(result);
  process.exit(result.refused.length > 0 ? 1 : 0);
}

// Read every note on the ledger, not one page: a page that ends before a fact makes that fact look
// absent and re-posts it. The store reports `complete`; an incomplete read stops the run.
const ledger = await store.listNotes(nodeId);
if (!ledger.complete) {
  console.error("refusing to post: the ledger read is incomplete, so posted facts cannot be told apart from missing ones");
  process.exit(1);
}
const have = new Set();
for (const note of ledger.notes) {
  const m = FACT_ID.exec(note.body);
  if (m) have.add(m[1]);
}
const todo = Object.keys(facts).filter((id) => !have.has(id)).sort();
console.log(`already on ledger: ${have.size}; to post: ${todo.length}`);

let posted = 0;
for (const fid of todo) {
  try {
    await store.appendNote(nodeId, render(facts[fid]));
    posted += 1;
  } catch (error) {
    console.error(`FAIL ${fid}: ${error.message}`);
    process.exit(1);
  }
  await new Promise((r) => setTimeout(r, paceMs));
}
console.log(`posted ${posted}`);
