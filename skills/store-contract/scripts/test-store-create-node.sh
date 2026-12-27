#!/usr/bin/env bash
# FR-127 (T-002): store_create_node creates a child item under a given node, with a title and a body, in the project's completed
# column, and returns the new item's key.
# Tracker: the itsaplan adapter gets an injected fetch that answers get_project (its completed column is neither the first nor
# named "Done", so only its stateType finds it), create_issue and get_issue, and records the calls. As the live tracker does,
# create_issue's reply carries the new issue's id and omits parentId, so the adapter must read the item back: get_issue shows it
# with parentId set to the node. Its columnId must be the completed column. A project with no completed column is refused before
# any create. An item whose read-back shows another parent is an orphan, and the call fails naming it; a read-back that fails
# names the item, so a retry does not make a second one.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/create.mjs" <<'JS'
// argv: <repo root>
import path from "node:path";
import { pathToFileURL } from "node:url";

const [repo] = process.argv.slice(2);
const { itsaplanStore } = await import(pathToFileURL(path.join(repo, "skills/store-contract/itsaplan/adapter.ts")).href);
const { storeTool } = await import(pathToFileURL(path.join(repo, "skills/store-contract/scripts/store-tools.ts")).href);
const fail = (message) => {
  console.error(`FAIL: ${message}`);
  process.exit(1);
};
const check = (ok, message) => {
  if (!ok) fail(message);
};
/** The error a call rejects with, or null if it resolves. */
const errorOf = async (promise) => {
  try {
    await promise;
    return null;
  } catch (error) {
    return error;
  }
};

const allColumns = [
  { id: 28, name: "Backlog", stateType: "backlog" },
  { id: 29, name: "Todo", stateType: "unstarted" },
  { id: 30, name: "In Progress", stateType: "started" },
  { id: 31, name: "Shipped", stateType: "completed" },
  { id: 32, name: "Dropped", stateType: "canceled" },
];
// A fake itsaplan: get_project lists `projectColumns`, and create_issue records the issue it was asked to make. Its reply
// omits parentId, as the live reply does. get_issue returns a created item with parentId set to the node it was created
// under, unless `readBackParent` overrides it (null: an orphan); `readBackFails` makes the read-back fail.
let projectColumns = allColumns;
let readBackParent; // undefined: the node the item was created under
let readBackFails = false;
const created = [];
const reads = [];
let nextId = 9000;
const rpcReply = (id, result) =>
  new Response(`data: ${JSON.stringify({ jsonrpc: "2.0", id, result: { content: [{ type: "text", text: JSON.stringify(result) }] } })}\n`, {
    headers: { "content-type": "text/event-stream" },
  });
const fetchImpl = async (url, init = {}) => {
  const { pathname } = new URL(String(url));
  if (pathname !== "/api/mcp") return new Response("not found", { status: 404 });
  const { id, params } = JSON.parse(String(init.body));
  if (params.name === "get_project") return rpcReply(id, { id: 1, labels: [], columns: projectColumns });
  if (params.name === "create_issue") {
    const issue = { id: nextId++, ...params.arguments };
    created.push(issue);
    const reply = { ...issue };
    delete reply.parentId;
    return rpcReply(id, reply);
  }
  if (params.name === "get_issue") {
    reads.push(params.arguments.issueId);
    const issue = created.find((c) => c.id === params.arguments.issueId);
    if (!issue) return new Response("no such issue", { status: 404 });
    if (readBackFails) return new Response("tracker unavailable", { status: 503 });
    return rpcReply(id, { ...issue, parentId: readBackParent === undefined ? issue.parentId : readBackParent });
  }
  return new Response(`unexpected tool ${params.name}`, { status: 500 });
};
const storeWith = () => itsaplanStore({ base: "https://itsaplan.test", scope: "APIPE", key: "test-key", fetchImpl });
const child = { title: "[FACT] F1.1", body: "**F1.1** a fact" };

// 1. FR-127: the reply carries the new item's key, the item's parent is the node, and its column is the completed one.
const store = storeWith();
const reply = await store.createChildNode("966", child);
check(created.length === 1, `create_issue ran ${created.length} times, not once`);
check(reply.id === "9000", `the reply carries ${JSON.stringify(reply)}, not the new item's key 9000`);
check(created[0].parentId === 966, `the item's parent is ${created[0].parentId}, not the node 966`);
check(created[0].columnId === 31, `the item is in column ${created[0].columnId}, not the completed column 31`);
check(created[0].projectKey === "APIPE" && created[0].title === child.title && created[0].description === child.body, "the project, title or body was not given to create_issue");
check(reads.includes(Number(reply.id)), "the new item was not read back with get_issue");

// 2. The tool's run gives the same reply for the same call, through the tool table's entry for store_create_node.
const tool = storeTool("store_create_node");
const viaTool = await tool.run(store, { parent: "966", ...child });
check(viaTool.id === "9001", `the tool's reply carries ${JSON.stringify(viaTool)}, not the new item's key 9001`);
check(created[1].parentId === 966 && created[1].columnId === 31, "the tool's item is not under node 966 in the completed column");

// 3. A project with no completed column: refused, and no item is created. A new store reads the project's columns.
projectColumns = allColumns.filter((c) => c.stateType !== "completed");
const before = created.length;
check((await errorOf(storeWith().createChildNode("966", child))) !== null, "a project with no completed column created an item");
check(created.length === before, "a project with no completed column still created an item");
projectColumns = allColumns;

// 4. The read-back shows no parent: the item is an orphan. The adapter refuses it and names the item.
readBackParent = null;
const orphan = await errorOf(storeWith().createChildNode("966", child));
readBackParent = undefined;
const orphaned = created[created.length - 1];
check(orphan !== null && /orphan/.test(orphan.message) && orphan.message.includes(String(orphaned.id)), `an item whose read-back shows no parent was not reported as an orphan naming it: ${orphan?.message}`);

// 5. The read-back fails after the create: the call fails and names the item, so a caller finds it instead of creating another.
readBackFails = true;
const unread = await errorOf(storeWith().createChildNode("966", child));
readBackFails = false;
const made = created[created.length - 1];
check(unread !== null && unread.message.includes(String(made.id)), `a failed read-back did not name the item it created: ${unread?.message}`);
console.log("tracker: store_create_node returns the new item's key, under the node, in the completed column");
JS

bun "$tmp/create.mjs" "$here" || exit 1

echo "create a node (FR-127): the reply carries the key, the parent is the node, the column is the completed one"
