#!/usr/bin/env bash
# The itsaplan adapter lists every issue of a project, though list_issues returns at most 500 rows per call and has no
# cursor. The fake below keeps that cap and the endpoint's other limits (sort by creation, createdTo exclusive, a limit
# of at most 500). Cases: more than 500 issues; creation times shared by several issues; one millisecond holding more
# than 500 issues (must report incomplete, not a short list); a small project (one call); a parent filter over more than
# 500 issues.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/window.mjs" <<'JS'
// argv: <repo root>
import path from "node:path";
import { pathToFileURL } from "node:url";

const [repo] = process.argv.slice(2);
const { itsaplanStore } = await import(pathToFileURL(path.join(repo, "skills/store-contract/itsaplan/adapter.ts")).href);
const fail = (message) => {
  console.error(`FAIL: ${message}`);
  process.exit(1);
};
const check = (ok, message) => {
  if (!ok) fail(message);
};

const T0 = Date.UTC(2026, 11, 1);
const at = (ms) => new Date(ms).toISOString();
let issues = [];
let listCalls = [];

/** The endpoint, as the adapter uses it: newest first by creation, createdTo exclusive, at most 500 rows. */
const listIssues = (args) => {
  check(args.sort === "created" && args.dir === "desc" && args.view === "full", `list_issues got ${JSON.stringify(args)}`);
  check(Number.isInteger(args.limit) && args.limit >= 1 && args.limit <= 500, `list_issues limit out of range: ${args.limit}`);
  listCalls.push(args);
  let rows = issues.filter((r) => args.parentId === undefined || r.parentId === args.parentId);
  if (args.createdFrom !== undefined) rows = rows.filter((r) => r.createdAt >= args.createdFrom);
  if (args.createdTo !== undefined) rows = rows.filter((r) => r.createdAt < args.createdTo);
  rows.sort((a, b) => (a.createdAt === b.createdAt ? a.id - b.id : a.createdAt < b.createdAt ? 1 : -1));
  return rows.slice(0, Math.min(args.limit, 500));
};

const reply = (id, payload) =>
  new Response(`data: ${JSON.stringify({ jsonrpc: "2.0", id, result: { content: [{ type: "text", text: JSON.stringify(payload) }] } })}\n`, {
    headers: { "content-type": "text/event-stream" },
  });
const fetchImpl = async (url, init = {}) => {
  const { pathname } = new URL(String(url));
  check(pathname === "/api/mcp", `unexpected route ${pathname}`);
  const { id, params } = JSON.parse(String(init.body));
  if (params.name === "get_project") return reply(id, { labels: [], columns: [{ id: 7, stateType: "backlog" }] });
  if (params.name === "list_issues") return reply(id, listIssues(params.arguments));
  fail(`the adapter called ${params.name}`);
};
const store = itsaplanStore({ base: "https://itsaplan.test", scope: "APIPE", key: "test-key", fetchImpl });

const make = (count, timeOf, parentOf = () => null) =>
  Array.from({ length: count }, (_, i) => ({
    id: 1000 + i,
    identifier: `APIPE-${i + 1}`,
    title: `issue ${i}`,
    parentId: parentOf(i),
    labelIds: [],
    columnId: 7,
    createdAt: at(timeOf(i)),
  }));
const uniqueIds = (nodes) => new Set(nodes.map((n) => n.id)).size;

// A. More than 500 issues, each created at its own time: every issue, once, in a few pages.
issues = make(1234, (i) => T0 + i * 1000);
listCalls = [];
{
  const { nodes, complete } = await store.listNodes();
  check(complete === true, "a listing of 1234 issues reported incomplete");
  check(nodes.length === 1234 && uniqueIds(nodes) === 1234, `expected 1234 unique issues, got ${nodes.length} with ${uniqueIds(nodes)} unique`);
  check(listCalls.length === 3, `expected 3 pages for 1234 issues, got ${listCalls.length}`);
  console.log("A: 1234 issues read in 3 pages, each once");
}

// B. More than 500 issues, several sharing each creation time, so pages overlap at the bounds.
issues = make(1200, (i) => T0 + Math.floor(i / 3) * 1000);
listCalls = [];
{
  const { nodes, complete } = await store.listNodes();
  check(complete === true, "a listing with shared creation times reported incomplete");
  check(nodes.length === 1200 && uniqueIds(nodes) === 1200, `expected 1200 unique issues with shared times, got ${nodes.length}`);
  console.log("B: 1200 issues with shared creation times, each once");
}

// C. One millisecond holds more than 500 issues: the listing cannot move past it, so it must say so.
issues = [...make(100, (i) => T0 + i * 1000), ...make(600, () => T0 + 10 * 60 * 1000).map((r, i) => ({ ...r, id: 5000 + i }))];
listCalls = [];
{
  const { nodes, complete } = await store.listNodes();
  check(complete === false, "a millisecond with more than 500 issues was reported complete");
  check(nodes.length === 500, `expected the 500 read before the stall, got ${nodes.length}`);
  console.log("C: a millisecond with 600 issues is reported incomplete");
}

// D. A small project is read in one call, as before.
issues = make(25, (i) => T0 + i * 1000);
listCalls = [];
{
  const { nodes, complete } = await store.listNodes();
  check(complete === true && nodes.length === 25, `expected 25 complete issues, got ${nodes.length}, complete ${complete}`);
  check(listCalls.length === 1, `a small project took ${listCalls.length} calls`);
  console.log("D: 25 issues in one call");
}

// E. A parent filter over more than 500 issues: only the parent's children, all read.
issues = make(1200, (i) => T0 + i * 1000, (i) => (i < 700 ? 9 : null));
listCalls = [];
{
  const { nodes, complete } = await store.listNodes({ parent: "9" });
  check(complete === true, "the parent-filtered listing reported incomplete");
  check(nodes.length === 700 && nodes.every((n) => n.parent === "9"), `expected 700 children of 9, got ${nodes.length}`);
  console.log("E: 700 children of a parent among 1200 issues, all read");
}

console.log("itsaplan list window: a listing reads every issue, or reports incomplete when it cannot");
JS

bun "$tmp/window.mjs" "$here" || exit 1
