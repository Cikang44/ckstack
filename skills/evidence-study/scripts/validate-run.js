#!/usr/bin/env node
/**
 * Validates that a research run in It's a Plan is internally complete.
 *
 * Itsaplan differences from Plane, each of which changes a check:
 *   - hierarchy is `parentId` (a number), and there is no `?parent=null`
 *     filter, so the tree is built client-side from a flat issue list
 *   - a comment's text is markdown in `body`, not `comment_html`
 *   - comments are read from the issue FEED, which interleaves activity rows,
 *     so rows must be filtered by `kind`
 *
 * Usage:
 *   node validate-run.js --root <id> --ledger <id> --report <id> \
 *        [--project <key> --map-doc <docId> [--report-doc <docId>]] \
 *        [--base https://itsaplan.cikang.dev] \
 *   With --map-doc, the study map and its decision register are checked, and the
 *   report is read from Docs (a "Report" child of the map, or --report-doc). The
 *   [REPORT] issue is then optional: it is only a pointer.
 *        [--key itp_... | --key-file path]
 *
 * Exit 1 means the run is not deliverable; it prints DEFECT: lines.
 */

import { readFileSync } from "node:fs";

const argv = process.argv.slice(2);
const arg = (name, fallback = null) => {
  const i = argv.indexOf(`--${name}`);
  return i >= 0 && argv[i + 1] ? argv[i + 1] : fallback;
};

const rootId = arg("root");
const ledgerId = arg("ledger");
const reportId = arg("report");
const mapDocId = arg("map-doc");
const reportDocId = arg("report-doc");
const base = (arg("base", process.env.ITSAPLAN_BASE ?? "https://itsaplan.cikang.dev")).replace(/\/+$/, "");
const project = arg("project", process.env.ITSAPLAN_PROJECT ?? "");

let key = arg("key", process.env.ITSAPLAN_API_KEY ?? "");
const keyFile = arg("key-file", process.env.ITSAPLAN_TOKEN_FILE ?? "");
// A missing or unreadable key file must be a usage error (exit 2), not an
// uncaught ENOENT with a stack trace — the script is run by agents that parse
// the exit code.
if (!key && keyFile) {
  try {
    key = readFileSync(keyFile, "utf8").trim();
  } catch (error) {
    console.error(`cannot read --key-file ${keyFile}: ${error.message}`);
    process.exit(2);
  }
}

if (!rootId) {
  console.error("usage: validate-run.js --root <id> [--ledger <id>] [--report <id>] --key <itp_...>");
  process.exit(2);
}
if (!key) {
  console.error("set --key or ITSAPLAN_API_KEY");
  process.exit(2);
}

const api = (path) => `${base}/api${path}`;

async function get(path) {
  const response = await fetch(api(path), { headers: { "x-api-key": key } });
  if (!response.ok) {
    throw new Error(`GET ${path} -> ${response.status} ${await response.text()}`);
  }
  return response.json();
}

/**
 * Issues are listed per project, so `--project` is required to read the tree.
 */
async function items() {
  if (project) {
    // The endpoint caps a page at 100 rows regardless of what is asked for, and
    // its nextCursor does not advance when re-sent, so there is no way to page.
    // A study large enough to exceed one page under-reports here; say so rather
    // than pretend the tree was fully read.
    const body = await get(`/projects/${project}/issues?limit=500`);
    const rows = Array.isArray(body) ? body : (body.items ?? body.results ?? []);
    if (!Array.isArray(body) && body.nextCursor) {
      notes.push(`project ${project} has more than ${rows.length} issues; the tree read is partial`);
    }
    return rows;
  }
  return [];
}

async function feed(issueId) {
  // The feed is cursor-paginated and silently caps a page (109 rows observed on a
  // 122-comment ledger), so a single read reports older facts as missing. The
  // cursor is a JSON object in the query string and must be URL-encoded; re-sending
  // it unchanged does not advance.
  const rows = [];
  let cursor = null;
  for (let page = 0; page < 40; page += 1) {
    const query = cursor
      ? `?limit=500&cursor=${encodeURIComponent(JSON.stringify(cursor))}`
      : "?limit=500";
    const body = await get(`/issues/${issueId}/feed${query}`);
    const batch = Array.isArray(body) ? body : (body.items ?? body.results ?? []);
    rows.push(...batch);
    cursor = Array.isArray(body) ? null : body.nextCursor;
    if (!cursor || batch.length === 0) break;
  }
  // Activity rows share the feed; only comments carry a fact.
  return rows.filter((row) => (row.kind ?? "comment") === "comment");
}

const text = (row) => String(row.body ?? row.comment_html ?? "");

// A fact's ID is the first token of its body. Bodies are markdown, so the real
// form is `**F1.7** title`; the rendered <strong> form is accepted too, so a
// ledger posted before the switch is still recognised rather than reported as
// missing. Matching only <strong> makes a correct ledger read as empty.
const FACT_ID = /^\s*(?:<p>)?\s*(?:\*\*|__(?:<(?:strong|b)>)?)?\s*((?:[A-Z][A-Z0-9]+-\d+\/)?[FS]\d+(?:\.\d+)?)/u;
// Fact ids come in three shapes and all three must be extractable, or the
// "every cited fact exists" check passes vacuously:
//   bare   F12        - one fact per comment, sequential within a run
//   dotted F1.7       - one fact per workstream section
//   qualified APIPE-26/F12 - a synthesis citing another run's ledger
// Getting this wrong is silent: a report citing only bare ids extracts zero
// citations, and zero citations trivially "all exist".
const CITED = /\b(?:[A-Z][A-Z0-9]+-\d+\/)?[FS]\d+(?:\.\d+)?\b/gu;

// Decision register rows carry one of these statuses in their Status column.
const REGISTER_STATUSES = ["proposed", "accepted", "superseded", "open"];

/**
 * Reads the first markdown table under a "## Decision register" heading into
 * rows keyed by lowercased header. Returns null when there is no such heading.
 */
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

try {
  const all = await items();
  const byId = new Map(all.map((item) => [String(item.id), item]));
  const root = byId.get(String(rootId)) ?? null;

  if (root === null) {
    problems.push(
      project
        ? `root issue ${rootId} not found in project ${project}`
        : "no --project given, so the tree could not be read; pass --project <key>",
    );
  }
  if (root && root.parentId != null) {
    problems.push(`root ${rootId} is itself a child; a run root must have no parent`);
  }

  const children = all.filter((item) => String(item.parentId) === String(rootId));

  const byName = (prefix) =>
    children.filter(
      (item) =>
        item.title?.startsWith(`[${prefix}]`) ||
        // A suffixed form ([LEDGER-MERGE]) is the same object kind, not a second ledger.
        item.title?.startsWith(`[${prefix}-`) ||
        new RegExp(`^\\[?${prefix}\\d`).test(item.title ?? ""),
    );

  // With a map or report doc, the report lives in Docs and the [REPORT] issue is only a pointer.
  const docMode = Boolean(mapDocId || reportDocId);
  for (const required of ["CHARTER", "LEDGER", "REPORT"]) {
    if (required === "REPORT" && docMode) continue;
    const found = byName(required);
    if (found.length === 0) problems.push(`no [${required}] issue under the root`);
    if (found.length > 1) {
      problems.push(`${found.length} [${required}] issues under the root; expected exactly 1`);
    }
  }

  const ledger = ledgerId ? byId.get(String(ledgerId)) : byName("LEDGER")[0];
  const report = reportId ? byId.get(String(reportId)) : byName("REPORT")[0];

  const factIds = new Set();
  if (ledger) {
    for (const row of await feed(ledger.id)) {
      const match = FACT_ID.exec(text(row));
      // The feed carries run status comments ("Paseo result: failed") and other
      // non-fact chatter alongside facts. Only note rows that look like an
      // attempted fact — an ID-shaped token anywhere in the body — so the report
      // does not drown a clean ledger in 80 lines of own noise.
      if (match === null) {
        if (/\b[FS]\d+\.\d+\b/u.test(text(row))) {
          notes.push(`comment ${String(row.id).slice(0, 8)} mentions a fact ID but is not parseable as one`);
        }
        continue;
      }
      if (factIds.has(match[1])) problems.push(`duplicate fact ID ${match[1]} on the ledger`);
      factIds.add(match[1]);
    }
    if (factIds.size === 0) problems.push("the ledger has no fact comments");
  }

  // In doc mode the [REPORT] issue is a pointer with no body, so only check its body without docs.
  if (report && !docMode) {
    // The project issue list returns a `snippet`, never a `description`, so
    // reading the body off the list row makes every report cite zero facts.
    // Fetch the full issue.
    const full = await get(`/issues/${report.id}`);
    const cited = new Set(String(full.description ?? "").match(CITED) ?? []);
    const missing = [...cited].filter((id) => !factIds.has(id));
    if (missing.length > 0) {
      problems.push(
        `report cites ${missing.length} fact(s) with no ledger comment: ${missing.slice(0, 8).join(", ")}`,
      );
    }
    notes.push(`report cites ${cited.size} fact(s); ledger holds ${factIds.size}`);
  }

  const decisions = byName("D");
  if (decisions.length === 0) problems.push("no [Dk] decision issues under the root");
  for (const decision of decisions) {
    const linked = (await feed(decision.id)).some((row) => text(row).includes("[LEDGER]"));
    if (!linked) {
      problems.push(`decision "${String(decision.title).slice(0, 40)}" has no [LEDGER] pointer comment`);
    }
  }

  if (docMode) {
    if (!project) {
      problems.push("doc checks read Docs, so they need --project <key>");
    } else {
      const citeCheck = (body, label) => {
        const cited = new Set(String(body ?? "").match(CITED) ?? []);
        const missing = [...cited].filter((id) => !factIds.has(id));
        if (missing.length > 0) {
          problems.push(`${label} cites ${missing.length} fact(s) with no ledger comment: ${missing.slice(0, 8).join(", ")}`);
        }
        notes.push(`${label} cites ${cited.size} fact(s); ledger holds ${factIds.size}`);
      };
      const docsBody = await get(`/projects/${project}/documents`);
      const docRows = Array.isArray(docsBody) ? docsBody : (docsBody.items ?? []);

      if (mapDocId) {
        const map = await get(`/projects/${project}/documents/${mapDocId}`);
        citeCheck(map.content, "map");

        const register = parseRegister(map.content ?? "");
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
            if (!decisionIds.has(id)) problems.push(`register row ${id} has no [${id}] issue under the root`);
          }
        }
      }

      const childReport = mapDocId
        ? docRows.find((d) => String(d.parentId) === String(mapDocId) && /^report/i.test(d.title ?? ""))
        : null;
      const reportDocFound = reportDocId ?? (childReport ? String(childReport.id) : null);
      if (reportDocFound) {
        const reportDoc = await get(`/projects/${project}/documents/${reportDocFound}`);
        citeCheck(reportDoc.content, "report");
      } else if (report) {
        // A study whose report is still a [REPORT] issue: its body is the report.
        const full = await get(`/issues/${report.id}`);
        citeCheck(full.description, "report issue");
      } else {
        problems.push("no report: pass --report-doc, create a 'Report' child under the map, or keep a [REPORT] issue with a body");
      }
    }
  }
} catch (error) {
  console.error(`validation failed to run: ${error.message}`);
  process.exit(2);
}

for (const note of notes) console.log(`note: ${note}`);
for (const problem of problems) console.error(`DEFECT: ${problem}`);

if (problems.length > 0) {
  console.error(`\n${problems.length} defect(s). This run is not deliverable.`);
  process.exit(1);
}

console.log("\nrun is complete: one root, scaffolding present, every cited fact on the ledger.");