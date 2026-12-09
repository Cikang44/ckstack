#!/usr/bin/env node
/**
 * Validates that a research run in Plane is internally complete.
 *
 * The defect this catches: a run that reports findings in files while leaving
 * no evidence in the tracker. The report cites fact IDs; the ledger holds
 * comments; if those two disagree, the run is not deliverable regardless of how
 * good the prose is.
 *
 * Usage:
 *   node validate-run.js --project <uuid> --root <work-item-uuid> \
 *     [--report <uuid>] [--ledger <uuid>] [--base https://plane.example] [--token-file path]
 *
 * Exit 0 = complete, 1 = defects found, 2 = usage/connection error.
 *
 * Deliberately dependency-free: the Conductor may invoke it from a worktree with
 * no node_modules.
 */

import { readFileSync } from "node:fs";

const argv = process.argv.slice(2);
function arg(name, fallback = null) {
  const i = argv.indexOf(`--${name}`);
  return i === -1 ? fallback : (argv[i + 1] ?? fallback);
}

const project = arg("project");
const rootId = arg("root");
const base = (arg("base", process.env.PLANE_BASE_URL ?? "")).replace(/\/+$/, "");
const workspace = arg("workspace", process.env.PLANE_WORKSPACE ?? "");
const tokenFile = arg("token-file", process.env.PLANE_TOKEN_FILE ?? "");
const reportId = arg("report");
const ledgerId = arg("ledger");

if (!project || !rootId || !base || !workspace || !tokenFile) {
  console.error(
    "usage: validate-run.js --project <uuid> --root <uuid> --workspace <slug> " +
      "--base <origin> --token-file <path> [--report <uuid>] [--ledger <uuid>]",
  );
  process.exit(2);
}

let token;
try {
  token = readFileSync(tokenFile, "utf8").trim();
} catch (error) {
  console.error(`cannot read token file ${tokenFile}: ${error.message}`);
  process.exit(2);
}

const api = `${base}/api/v1/workspaces/${workspace}/projects/${project}`;

async function get(path) {
  const response = await fetch(api + path, { headers: { "X-Api-Key": token } });
  if (!response.ok) {
    throw new Error(`${path} -> ${response.status} ${(await response.text()).slice(0, 160)}`);
  }
  return response.json();
}

/** Every work item in the tree, following `parent` from the root. */
async function tree() {
  const body = await get("/work-items/?per_page=200");
  const items = Array.isArray(body) ? body : (body.results ?? []);
  const children = items.filter((item) => item.parent === rootId);
  const root = items.find((item) => item.id === rootId) ?? null;
  return { root, items, children };
}

// Accept <strong>, <b>, and a bare ID at the start of a comment. Subagents
// emitted all three; matching only <strong> under-reported the ledger and made
// the "cited but missing" check fire on facts that were present.
const FACT_ID = /(?:<(?:strong|b)>\s*(F\d+\.\d+|S\d+\.\d+)\s*<\/(?:strong|b)>)|^(?:\s*<p>)?\s*(F\d+\.\d+|S\d+\.\d+)\b/u;
const CITED = /\bF\d+\.\d+\b|\bS\d+\.\d+\b/gu;

async function comments(itemId) {
  const body = await get(`/work-items/${itemId}/comments/?per_page=200`);
  return Array.isArray(body) ? body : (body.results ?? []);
}

function htmlToText(html) {
  return (html ?? "").replace(/<[^>]*>/gu, " ").replace(/\s+/gu, " ").trim();
}

const problems = [];
const notes = [];

try {
  const { root, children } = await tree();

  // 1. The run has a single root.
  if (root === null) problems.push(`root item ${rootId} not found in this project`);
  if (root !== null && root.parent !== null) {
    problems.push(`root ${rootId} is itself a child; a run root must have no parent`);
  }

  const byName = (prefix) =>
    children.filter(
      (item) =>
        item.name.startsWith(`[${prefix}]`) ||
        new RegExp(`^\\[?${prefix}\\d`).test(item.name),
    );

  // 2. Required scaffolding exists as children of the root.
  for (const required of ["CHARTER", "LEDGER", "REPORT"]) {
    const found = byName(required);
    if (found.length === 0) problems.push(`no [${required}] item under the root`);
    if (found.length > 1) {
      problems.push(`${found.length} [${required}] items under the root; expected exactly 1`);
    }
  }

  const ledger = ledgerId
    ? children.find((item) => item.id === ledgerId)
    : byName("LEDGER")[0];
  const report = reportId
    ? children.find((item) => item.id === reportId)
    : byName("REPORT")[0];

  // 3. The ledger holds facts, and their IDs are unique.
  const factIds = new Set();
  if (ledger !== undefined) {
    const rows = await comments(ledger.id);
    for (const row of rows) {
      const match = FACT_ID.exec(row.comment_html ?? "");
      if (match === null) {
        notes.push(`unparsed comment on ledger ${row.id.slice(0, 8)} (no fact ID)`);
        continue;
      }
      const fid = match[1] ?? match[2];
      if (factIds.has(fid)) problems.push(`duplicate fact ID ${fid} on the ledger`);
      factIds.add(fid);
    }
    if (factIds.size === 0) problems.push("the ledger has no fact comments");
  }

  // 4. Every fact the report cites exists on the ledger.
  if (report !== undefined) {
    const text = htmlToText(report.description_html);
    const cited = new Set(text.match(CITED) ?? []);
    const missing = [...cited].filter((id) => !factIds.has(id));
    if (missing.length > 0) {
      problems.push(
        `report cites ${missing.length} fact(s) with no ledger comment: ${missing.slice(0, 8).join(", ")}`,
      );
    }
    notes.push(`report cites ${cited.size} fact(s); ledger holds ${factIds.size}`);
  }

  // 5. Decisions exist and point at the evidence.
  const decisions = byName("D");
  if (decisions.length === 0) problems.push("no [Dk] decision items under the root");
  for (const decision of decisions) {
    const rows = await comments(decision.id);
    const linked = rows.some((row) => (row.comment_html ?? "").includes("[LEDGER]"));
    if (!linked) {
      problems.push(`decision "${decision.name.slice(0, 40)}" has no [LEDGER] pointer comment`);
    }
  }

  // 6. Items carry the study label, so cross-project queries work.
  const unlabelled = children.filter(
    (item) => !(item.labels ?? []).some((label) => String(label.id ?? label).length > 0),
  ).length;
  if (unlabelled === children.length && children.length > 0) {
    notes.push("no child carries a label; study:<slug> labelling is recommended");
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