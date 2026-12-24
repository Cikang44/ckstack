#!/usr/bin/env bun
/**
 * Validates that a research run is internally complete in its study store.
 *
 * Run with bun, not node: the store modules are TypeScript whose imports name `.js` files, which only bun resolves.
 *
 * Store-neutral: every read goes through the contract in skills/store-contract/references/store-contract.md, implemented
 * by skills/store-contract/scripts/study-store.ts. Two stores are supported:
 *   --store itsaplan   --project <key> --base <url>   (through the store daemon, FR-108: no key is read here)
 *   --store files      --store-dir <dir>
 *
 * Usage:
 *   validate-run.js --store <kind> --root <nodeId> [--ledger <nodeId>] [--report <nodeId>]
 *                   [--map-doc <docId> [--report-doc <docId>]] [--quotes]
 *
 * With --map-doc, the study map and its decision register are checked, and the report is read from
 * documents (a "Report" child of the map, or --report-doc). The [REPORT] node is then only a pointer.
 * Without it, the report is the [REPORT] node's own body.
 *
 * A fact is either a comment on the ledger (the legacy form, cited as `F16`) or a child item of the ledger whose
 * title opens with its ID (`F16 — claim`, cited as `F16 [APIPE-540]`, the item's key). The keyed form is checked:
 * the key must name the item that holds that fact. A bare citation of an item-held fact is a defect.
 *
 * With --quotes, every ledger fact's quote is re-checked at its cited URL (quote-check.js). A quote
 * that is not on a readable page, or a source that is gone, is a defect unless the fact carries
 * `Quote check: accepted — <reason>` after triage. Blocked or unreadable sources are notes, not defects.
 * This makes a network call per cited source, so it is opt-in.
 *
 * Exit 0 complete, 1 defects (the run is not deliverable; DEFECT: lines), 2 usage or read error.
 */

import { existsSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { openStore, StoreError } from "../../store-contract/scripts/study-store.ts";
import { checkFact } from "./quote-check.js";

const argv = process.argv.slice(2);
const arg = (name, fallback = null) => {
  const i = argv.indexOf(`--${name}`);
  return i >= 0 && argv[i + 1] ? argv[i + 1] : fallback;
};

const kind = arg("store");
if (kind !== "files" && kind !== "itsaplan") {
  console.error("choose a store: --store files --store-dir <folder>, or --store itsaplan --project <key> --base <url>");
  process.exit(2);
}
const rootId = arg("root");
const ledgerId = arg("ledger");
const reportId = arg("report");
const mapDocId = arg("map-doc");
const reportDocId = arg("report-doc");
const quotes = argv.includes("--quotes");
const project = arg("project", process.env.ITSAPLAN_PROJECT ?? "");
const base = arg("base", process.env.ITSAPLAN_BASE ?? "");
if (kind === "itsaplan" && !base) {
  console.error("the itsaplan store needs --base <origin> or ITSAPLAN_BASE");
  process.exit(2);
}

if (!rootId) {
  console.error("usage: validate-run.js --store <itsaplan|files> --root <id> [--ledger <id>] [--report <id>] [--map-doc <id>] [--report-doc <id>]");
  process.exit(2);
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
  };
}

let store;
try {
  store = kind === "files" ? await openStore({ kind, dir: arg("store-dir"), create: process.argv.includes("--create-store") }) : daemonStore(project, base);
} catch (error) {
  console.error(error.message);
  process.exit(2);
}
console.error(`store: ${store.describe()}`);

// Fact IDs are the first token of a note's body. Bodies are markdown, so the usual form is `**F1.7** title`;
// the rendered <strong> form is accepted too, so a ledger posted before a format switch still counts.
const FACT_ID = /^\s*(?:<p>)?\s*(?:\*\*|__(?:<(?:strong|b)>)?)?\s*((?:[A-Z][A-Z0-9]+-\d+\/)?[FS]\d+(?:\.\d+)?)/u;
// Fact ids come in three shapes and all three must be extractable, or the "every cited fact exists"
// check passes vacuously: bare F12, dotted F1.7, and qualified PROJ-26/F12 (a synthesis citing another ledger).
// Only F is a citation. An S and digits in prose (a spike label such as S3, or a product name) is not a fact, and
// counting it produced false "cites a fact with no ledger comment" defects.
const CITED = /\b(?:[A-Z][A-Z0-9]+-\d+\/)?F\d+(?:\.\d+)?\b/gu;
// A fact can also be an item under the ledger, not a comment. Its title opens with its ID, bracketed or not:
// `F16 — claim` or `[F16] claim`. Only F-IDs count: a `[Sn]` spike item under the ledger is not a fact.
const FACT_ITEM = /^\s*\[?(F\d+(?:\.\d+)?)\]?(?=[\s:—–-]|$)/u;
// A keyed citation names the item that holds the fact: `F16 [APIPE-540]`. The key is the item's identifier, or its id
// in a files store. The link is checkable, because the key must resolve to that item.
const KEYED = /\b((?:F|S)\d+(?:\.\d+)?)\s*\[([A-Za-z0-9][A-Za-z0-9._-]{0,63})\]/gu;

// Decision register rows carry one of these statuses in their Status column.
const REGISTER_STATUSES = ["proposed", "accepted", "superseded", "open"];

/** Reads the first markdown table under a "## Decision register" heading. Null when absent. */
function parseRegister(markdown) {
  const lines = String(markdown).split("\n");
  const start = lines.findIndex((line) => /^#{1,3}\s+Decision register/i.test(line));
  if (start < 0) return null;
  const rows = [];
  let header = null;
  for (const line of lines.slice(start + 1)) {
    if (/^#{1,3}\s/.test(line)) break;
    if (!line.trim().startsWith("|")) continue;
    const cells = line.split("|").slice(1, -1).map((cell) => cell.trim());
    if (cells.every((cell) => /^:?-+:?$/.test(cell))) continue; // the separator row
    if (header === null) {
      header = cells.map((cell) => cell.toLowerCase());
      continue;
    }
    rows.push(Object.fromEntries(header.map((name, i) => [name, cells[i] ?? ""])));
  }
  return { header, rows };
}

const problems = [];
const notes = [];

/**
 * Pointer check. A sentence that calls a study or issue "current" must name a live node: a study
 * can be superseded, and the correction that moves the pointer is itself a note that can point at
 * the wrong or an archived node (the research-factory study's "current verdict study" pointed at a
 * draft). Historical mentions are not checked: only a sentence that asserts currency is.
 * Keys are checked only when the store has identifiers; other projects' keys are skipped.
 */
/**
 * Ids of notes that a later reply declares superseded. Corrections are new notes plus a reply (the
 * store contract), so a wrong pointer is retired by a reply that says so, not by editing it.
 */
function supersededIds(notes) {
  const out = new Set();
  for (const note of notes) {
    if (note.replyTo && /supersed/i.test(note.body)) out.add(String(note.replyTo));
  }
  return out;
}

function currentPointerProblems(body, label, liveIds, liveKeys) {
  const out = [];
  for (const sentence of String(body ?? "").split(/(?<=[.!?])\s+|\n+/)) {
    if (!/\bcurrent\b/i.test(sentence)) continue;
    if (liveKeys.size > 0) {
      for (const m of sentence.matchAll(/\b([A-Z][A-Z0-9]+)-(\d+)\b/g)) {
        if (m[1] !== project) continue;
        if (!liveKeys.has(m[0])) out.push(`${label} calls ${m[0]} current, but ${m[0]} is not a live node in ${project}`);
      }
    }
    for (const m of sentence.matchAll(/\bissue\s+#?(\d+)\b/gi)) {
      if (!liveIds.has(m[1])) out.push(`${label} calls issue ${m[1]} current, but issue ${m[1]} is not a live node`);
    }
  }
  return out;
}

/**
 * Citation check for one body: a map, a report document, or a report node. A keyed citation `F16 [KEY]` must name
 * the item that holds F16 under the ledger. A bare `F16` is the legacy form: it still counts for a fact held as a
 * ledger comment, and for an item it is a defect, because the citation then has no link to the item.
 */
function citationProblems(body, label, { factIds, factItems, nodeByKey }) {
  const text = String(body ?? "");
  const out = [];
  const keyed = [...text.matchAll(KEYED)];
  for (const [, id, key] of keyed) {
    const node = nodeByKey.get(key);
    const item = factItems.get(id);
    if (!item || !node || String(node.id) !== String(item.id)) {
      out.push(`${label} cites ${id} [${key}], but ${key} is not the item that holds ${id} under the ledger`);
    }
  }
  const cited = new Set(text.replace(KEYED, " ").match(CITED) ?? []);
  const missing = [...cited].filter((id) => !factIds.has(id));
  if (missing.length > 0) {
    out.push(`${label} cites ${missing.length} fact(s) with no ledger comment or item: ${missing.slice(0, 8).join(", ")}`);
  }
  const bare = [...cited].filter((id) => factItems.has(id));
  if (bare.length > 0) {
    out.push(
      `${label} cites ${bare.length} fact(s) held as ledger items without their key: ${bare.slice(0, 8).join(", ")}. ` +
        "Cite them as F16 [KEY], for example F16 [APIPE-540]",
    );
  }
  return { problems: out, cited: new Set([...cited, ...keyed.map((m) => m[1])]) };
}

try {
  const listed = await store.listNodes();
  if (!listed.complete) {
    notes.push(`${store.describe()} has more nodes than one list read returns; the tree read is partial`);
  }
  const all = listed.nodes;
  const byId = new Map(all.map((node) => [node.id, node]));
  const liveIds = new Set(all.map((node) => String(node.id)));
  const liveKeys = new Set(all.map((node) => node.identifier).filter(Boolean));
  // A key names a node by its identifier (itsaplan) or its id (files store).
  const nodeByKey = new Map();
  for (const node of all) {
    if (node.identifier) nodeByKey.set(String(node.identifier), node);
    nodeByKey.set(String(node.id), node);
  }
  const root = byId.get(String(rootId)) ?? null;

  if (root === null) {
    problems.push(`root ${rootId} not found in ${store.describe()}`);
  }
  if (root && root.parent !== null) {
    problems.push(`root ${rootId} is itself a child; a run root must have no parent`);
  }

  const children = all.filter((node) => node.parent === String(rootId));

  const byName = (prefix) =>
    children.filter(
      (node) =>
        node.title?.startsWith(`[${prefix}]`) ||
        // A suffixed form ([LEDGER-MERGE]) is the same object kind, not a second ledger.
        node.title?.startsWith(`[${prefix}-`) ||
        new RegExp(`^\\[?${prefix}\\d`).test(node.title ?? ""),
    );

  // With a map or report document, the report is a document and the [REPORT] node is only a pointer.
  const docMode = Boolean(mapDocId || reportDocId);
  for (const required of ["CHARTER", "LEDGER", "REPORT"]) {
    if (required === "REPORT" && docMode) continue;
    const found = byName(required);
    if (found.length === 0) problems.push(`no [${required}] node under the root`);
    if (found.length > 1) {
      problems.push(`${found.length} [${required}] nodes under the root; expected exactly 1`);
    }
  }

  const ledger = ledgerId ? byId.get(String(ledgerId)) : byName("LEDGER")[0];
  const report = reportId ? byId.get(String(reportId)) : byName("REPORT")[0];

  const factIds = new Set();
  const factItems = new Map(); // fact ID -> the ledger's item that holds it
  const quoteFacts = [];
  if (ledger) {
    const ledgerRead = await store.listNotes(ledger.id);
    if (!ledgerRead.complete) {
      problems.push("the ledger read is incomplete, so its citations cannot be certified; re-run or read it in parts");
    }
    for (const note of ledgerRead.notes) {
      const match = FACT_ID.exec(note.body);
      // Run status comments and other chatter share the ledger. Only note rows that look like an
      // attempted fact (an ID-shaped token anywhere in the body), so chatter does not drown the report.
      if (match === null) {
        if (/\b[FS]\d+\.\d+\b/u.test(note.body)) {
          notes.push(`comment ${String(note.id).slice(0, 8)} mentions a fact ID but is not parseable as one`);
        }
        continue;
      }
      if (factIds.has(match[1])) problems.push(`duplicate fact ID ${match[1]} on the ledger`);
      factIds.add(match[1]);
      quoteFacts.push({ id: match[1], body: note.body });
    }
    // Facts held as items: children of the ledger whose titles open with a fact ID. A note and an item cannot
    // carry the same ID, and neither can two items.
    for (const node of all) {
      if (String(node.parent) !== String(ledger.id)) continue;
      const m = FACT_ITEM.exec(node.title ?? "");
      if (m === null) continue;
      if (factItems.has(m[1])) {
        problems.push(`duplicate fact ID ${m[1]}: two items under the ledger carry it`);
        continue;
      }
      if (factIds.has(m[1])) {
        problems.push(`duplicate fact ID ${m[1]}: a ledger note and item ${node.identifier ?? node.id} both carry it`);
        continue;
      }
      factItems.set(m[1], node);
      factIds.add(m[1]);
    }
    const superseded = supersededIds(ledgerRead.notes);
    for (const note of ledgerRead.notes) {
      if (superseded.has(String(note.id))) continue;
      problems.push(...currentPointerProblems(note.body, `ledger comment ${String(note.id).slice(0, 8)}`, liveIds, liveKeys));
    }
    if (factIds.size === 0) problems.push("the ledger has no facts (no fact comments or items)");

    if (quotes) {
      // An item's body is its description: the grades, sources and quote the fact was posted with.
      for (const [id, node] of factItems) {
        const read = await store.readNode(node.id);
        quoteFacts.push({ id, body: read.body ?? "" });
      }
      const tally = { verified: 0, accepted: 0, unverifiable: 0, failed: 0 };
      for (const fact of quoteFacts) {
        const result = await checkFact(fact);
        if (result.verdict === "failed") {
          tally.failed += 1;
          const where = result.urls ? ` (${result.urls[0]})` : "";
          problems.push(
            `quote for ${fact.id} is not verified: ${result.detail}${where}. Fix the quote, or after triage record "Quote check: accepted — <reason>" on the fact`,
          );
        } else if (result.verdict === "accepted") {
          tally.accepted += 1;
          notes.push(`${fact.id} quote accepted after triage: ${result.reason}`);
        } else if (result.verdict === "unverifiable") {
          tally.unverifiable += 1;
          notes.push(`${fact.id} quote not checked: ${result.detail}`);
        } else if (result.verdict === "verified") {
          tally.verified += 1;
        }
      }
      notes.push(
        `quote check: ${tally.verified} verified, ${tally.accepted} accepted after triage, ` +
          `${tally.unverifiable} unverifiable, ${tally.failed} failed`,
      );
    }
  }

  if (report && !docMode) {
    const full = await store.readNode(report.id);
    const check = citationProblems(full.body, "report", { factIds, factItems, nodeByKey });
    problems.push(...check.problems);
    notes.push(`report cites ${check.cited.size} fact(s); ledger holds ${factIds.size}`);
  }

  const decisions = byName("D");
  if (decisions.length === 0) problems.push("no [Dk] decision nodes under the root");
  for (const decision of decisions) {
    const decisionNotes = (await store.listNotes(decision.id)).notes;
    const linked = decisionNotes.some((note) => note.body.includes("[LEDGER]"));
    if (!linked) {
      problems.push(`decision "${String(decision.title).slice(0, 40)}" has no [LEDGER] pointer comment`);
    }
    const superseded = supersededIds(decisionNotes);
    for (const note of decisionNotes) {
      if (superseded.has(String(note.id))) continue;
      problems.push(...currentPointerProblems(note.body, `decision ${String(decision.title).slice(0, 12)} comment`, liveIds, liveKeys));
    }
  }

  if (docMode) {
    if (store.kind === "itsaplan" && !project) {
      problems.push("doc checks read itsaplan documents, so they need --project <key>");
    } else {
      const citeCheck = (body, label) => {
        const check = citationProblems(body, label, { factIds, factItems, nodeByKey });
        problems.push(...check.problems);
        notes.push(`${label} cites ${check.cited.size} fact(s); ledger holds ${factIds.size}`);
      };
      const docs = await store.listDocuments();
      if (!docs.complete) notes.push("the document list is partial; a report child may be missed");

      if (mapDocId) {
        const map = await store.readDocument(mapDocId);
        citeCheck(map.text, "map");
        problems.push(...currentPointerProblems(map.text, "map", liveIds, liveKeys));

        const register = parseRegister(map.text ?? "");
        if (!register) {
          problems.push("map has no '## Decision register' section");
        } else {
          const registerIds = new Set();
          for (const row of register.rows) {
            const id = row.id ?? "";
            if (!/^D\d+$/.test(id)) {
              problems.push(`register row has no decision ID: "${id}"`);
              continue;
            }
            registerIds.add(id);
            const word = (row.status ?? "").toLowerCase().split(/[\s,(]/)[0];
            if (!REGISTER_STATUSES.includes(word)) {
              problems.push(`register ${id} has status "${row.status ?? ""}"; expected one of ${REGISTER_STATUSES.join(", ")}`);
            }
            if (word === "superseded" && !/replaced by D\d+/i.test(Object.values(row).join(" "))) {
              problems.push(`register ${id} is superseded but names no replacement ("replaced by Dn")`);
            }
          }
          const decisionIds = new Set(
            decisions.map((d) => (String(d.title).match(/^\[?(D\d+)\]/) ?? [])[1]).filter(Boolean),
          );
          for (const id of decisionIds) {
            if (!registerIds.has(id)) problems.push(`decision [${id}] is not in the map's register`);
          }
          for (const id of registerIds) {
            if (!decisionIds.has(id)) problems.push(`register row ${id} has no [${id}] node under the root`);
          }
        }
      }

      const childReport = mapDocId
        ? docs.documents.find((d) => d.parent === String(mapDocId) && /^report/i.test(d.title ?? ""))
        : null;
      const reportDocFound = reportDocId ?? (childReport ? childReport.id : null);
      if (reportDocFound) {
        const reportDoc = await store.readDocument(reportDocFound);
        citeCheck(reportDoc.text, "report");
      } else if (report) {
        // A study whose report is still a [REPORT] node: its body is the report.
        const full = await store.readNode(report.id);
        citeCheck(full.body, "report node");
      } else {
        problems.push("no report: pass --report-doc, create a 'Report' child under the map, or keep a [REPORT] node with a body");
      }
    }
  }
} catch (error) {
  if (error instanceof StoreError) {
    console.error(`validation failed to run: ${error.message}`);
    process.exit(2);
  }
  throw error;
}

for (const note of notes) console.log(`note: ${note}`);
for (const problem of problems) console.error(`DEFECT: ${problem}`);

if (problems.length > 0) {
  console.error(`\n${problems.length} defect(s). This run is not deliverable.`);
  process.exit(1);
}

console.log("\nrun is complete: one root, scaffolding present, every cited fact on the ledger.");
