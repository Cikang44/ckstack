#!/usr/bin/env bash
# FR-110 (S-002): a write reported as failed is absent from a files store afterwards, and a retried tracker write lands once.
# Files: the files adapter's test-only fault makes a write fail after its file is written, and again after its index rows are
# written. The failed write must leave no file, no index row and no lock, and the retry must land once.
# Tracker: the itsaplan adapter gets an injected fetch that can land a note and then report failure. A lost reply, a dropped
# connection and a caller's retry with the same request key must each leave one note on the node.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/files.mjs" <<'JS'
// argv: <repo root> <temp dir>
import fs from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";

const [repo, tmp] = process.argv.slice(2);
const { filesStore, initFilesStore } = await import(pathToFileURL(path.join(repo, "skills/store-contract/files/adapter.ts")).href);
const dir = path.join(tmp, "files-store");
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
const bodiesOf = async (store, nodeId) => (await store.listNotes(nodeId)).notes.map((n) => n.body).join("|");

initFilesStore(dir);
{
  const seed = filesStore({ dir });
  await seed.createNode({ id: "2", title: "[LEDGER] Facts", labels: ["ledger"] });
  await seed.appendNote("2", "A-first-write");
  await seed.createDocument({ id: "5", title: "Plan", text: "v1 text", version: 1 });
  seed.close();
}

// A. The write fails after its note file is written, before the index is touched.
{
  const store = filesStore({ dir, testFault: "after-file" });
  check((await errorOf(store.appendNote("2", "B-failed"))) !== null, "the injected fault did not fail the note write");
  check(!fs.readdirSync(path.join(dir, "notes", "2")).some((f) => f.startsWith("2-2-")), "the failed note's file is still on disk");
  check(!fs.existsSync(path.join(dir, ".lock")), "the folder lock was not released after the failed write");
  check((await bodiesOf(store, "2")) === "A-first-write", `listNotes shows the failed note: ${await bodiesOf(store, "2")}`);
  check((await store.searchNotes("B-failed")).notes.length === 0, "the index finds the failed note");
  const retry = await store.appendNote("2", "B-retry");
  check(/^2-2-r[0-9a-f]{8}$/.test(retry.id), `the retry should take the seq the failed write left free, got ${retry.id}`);
  check((await bodiesOf(store, "2")) === "A-first-write|B-retry", `the retry did not land once: ${await bodiesOf(store, "2")}`);
  store.close();
}

// B. The write fails after its note file and its index rows are written. The node's index row holds the note's text
// (a node's search text includes its notes), so that row must be rebuilt too.
{
  const store = filesStore({ dir, testFault: "after-index" });
  check((await errorOf(store.appendNote("2", "C-after-index"))) !== null, "the injected fault did not fail the note write after its index rows");
  check(!fs.readdirSync(path.join(dir, "notes", "2")).some((f) => f.startsWith("2-3-")), "the failed note's file is still on disk");
  check((await store.searchNotes("C-after-index")).notes.length === 0, "the index still holds the failed note");
  check((await store.searchNodes("C-after-index")).ids.length === 0, "the node's index row still holds the failed note's text");
  check((await bodiesOf(store, "2")) === "A-first-write|B-retry", `listNotes shows the failed note: ${await bodiesOf(store, "2")}`);
  const retry = await store.appendNote("2", "C-retry");
  check(/^2-3-r[0-9a-f]{8}$/.test(retry.id), `the retry should take the seq the failed write left free, got ${retry.id}`);
  check((await store.searchNodes("C-retry")).ids.join() === "2", "the retried note is not in the node's index row");
  check((await bodiesOf(store, "2")) === "A-first-write|B-retry|C-retry", `the retry did not land once: ${await bodiesOf(store, "2")}`);
  store.close();
}

// C. A document write fails after the document file is replaced: the previous bytes come back, and the retry advances the version once.
{
  const docFile = path.join(dir, "documents", "5.md");
  const previous = fs.readFileSync(docFile, "utf8");
  const store = filesStore({ dir, testFault: "after-file" });
  check((await errorOf(store.writeDocument("5", "v2 text", 1))) !== null, "the injected fault did not fail the document write");
  check(fs.readFileSync(docFile, "utf8") === previous, "the document's previous bytes were not put back");
  const doc = await store.readDocument("5");
  check(doc.version === 1 && doc.text === "v1 text", `the failed write changed the document: version ${doc.version}, text ${doc.text}`);
  const again = await store.writeDocument("5", "v2 text", 1);
  check(again.version === 2, `the retry should advance the version once, got ${again.version}`);
  check((await store.searchDocuments("v2 text")).ids.join() === "5", "the index does not find the retried document text");
  store.close();
}

// D. A node write fails after its index row is written, and no file existed before: the file is removed and so is the row.
{
  const store = filesStore({ dir, testFault: "after-index" });
  check((await errorOf(store.createNode({ id: "7", title: "Doomed node" }))) !== null, "the injected fault did not fail the node write");
  check(!fs.existsSync(path.join(dir, "nodes", "7.md")), "the failed node's file is still on disk");
  check(!(await store.listNodes()).nodes.some((n) => n.id === "7"), "listNodes still shows the failed node");
  check((await store.searchNodes("Doomed")).ids.length === 0, "the index still finds the failed node");
  check((await errorOf(store.readNode("7"))) !== null, "readNode finds the failed node");
  await store.createNode({ id: "7", title: "Doomed node" }); // EEXIST if the failed write had left its file behind
  check((await store.listNodes()).nodes.some((n) => n.id === "7"), "the retried node is not listed");
  store.close();
}
console.log("files: a failed write leaves no file, no index row and no lock; its retry lands once");
JS

cat > "$tmp/itsaplan.mjs" <<'JS'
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
/** The error a call rejects with, or null if it resolves. */
const errorOf = async (promise) => {
  try {
    await promise;
    return null;
  } catch (error) {
    return error;
  }
};

// A fake itsaplan: the issue feed (REST) and add_comment (MCP). Each add_comment takes the next mode from `modes`:
//   ok                          the comment lands and the reply carries its id
//   land-then-502               the comment lands, and the reply is lost (502)
//   land-then-throw             the comment lands, and the connection drops
//   land-then-throw-feed-down   as land-then-throw, and the next feed read fails
//   lost                        the write fails before the comment lands (503)
const comments = [];
const modes = [];
let feedFailures = 0;
let nextId = 500;
const rpcReply = (id, result) =>
  new Response(`data: ${JSON.stringify({ jsonrpc: "2.0", id, result: { content: [{ type: "text", text: JSON.stringify(result) }] } })}\n`, {
    headers: { "content-type": "text/event-stream" },
  });
const fetchImpl = async (url, init = {}) => {
  const { pathname } = new URL(String(url));
  if (pathname === "/api/mcp") {
    const { id, params } = JSON.parse(String(init.body));
    check(params.name === "add_comment", `the adapter called ${params.name}, not add_comment`);
    const mode = modes.shift() ?? "ok";
    if (mode === "lost") return new Response("Service Unavailable", { status: 503 });
    const comment = {
      id: nextId++,
      kind: "comment",
      body: params.arguments.body,
      replyToId: params.arguments.replyToId ?? null,
      createdAt: new Date().toISOString(),
    };
    comments.push(comment);
    if (mode === "ok") return rpcReply(id, { id: comment.id });
    if (mode === "land-then-502") return new Response("Bad Gateway", { status: 502 });
    if (mode === "land-then-throw") throw new TypeError("socket hang up");
    if (mode === "land-then-throw-feed-down") {
      feedFailures = 1;
      throw new TypeError("socket hang up");
    }
    fail(`unknown mode ${mode}`);
  }
  if (pathname.endsWith("/feed")) {
    if (feedFailures > 0) {
      feedFailures -= 1;
      return new Response("feed unavailable", { status: 500 });
    }
    return new Response(JSON.stringify({ items: comments, nextCursor: null }), { headers: { "content-type": "application/json" } });
  }
  return new Response("not found", { status: 404 });
};

const store = itsaplanStore({ base: "https://itsaplan.test", scope: "APIPE", key: "test-key", fetchImpl });
const landed = (text) => comments.filter((c) => c.body.includes(text)).length;
const write = (body, options) => store.appendNote("2", body, options);
const orFail = (label) => (error) => fail(`${label}: ${error.message}`);

// 1. The comment lands and its reply is lost: the adapter finds the key on the node and does not write again.
modes.push("land-then-502");
const lostReply = await write("T-lost-reply").catch(orFail("a lost reply failed the write"));
check(landed("T-lost-reply") === 1, `a lost reply wrote the note ${landed("T-lost-reply")} times`);
check(lostReply.id === String(comments.at(-1).id), `the write returned ${lostReply.id}, not the id the note landed with`);

// 2. The write never lands: the first attempt fails, and the retry writes the note once.
modes.push("lost", "ok");
await write("T-retry").catch(orFail("a write that never landed was not retried"));
check(landed("T-retry") === 1, `a retried write wrote the note ${landed("T-retry")} times`);

// 3. The connection drops after the comment lands.
modes.push("land-then-throw");
await write("T-dropped").catch(orFail("a dropped connection failed the write"));
check(landed("T-dropped") === 1, `a dropped connection wrote the note ${landed("T-dropped")} times`);

// 4. A caller retries with the same request key. The first write lands, then the lookup fails, so the caller is told it failed.
//    The caller's retry finds the key on the node and writes nothing.
const key = "req-caller-1";
modes.push("land-then-throw-feed-down");
check((await errorOf(write("T-caller", { requestKey: key }))) !== null, "a write whose lookup failed was reported as written");
check(landed("T-caller") === 1, `the note landed ${landed("T-caller")} times before the caller's retry`);
const retried = await write("T-caller", { requestKey: key }).catch(orFail("the caller's retry failed"));
check(landed("T-caller") === 1, `the caller's retry wrote the note again (${landed("T-caller")} times)`);
check(retried.id === String(comments.find((c) => c.body.includes(key)).id), "the retry did not return the note that landed");

// 5. Reads give back the caller's body, without the request key.
modes.push("ok");
await write("T-plain").catch(orFail("a plain write failed"));
const bodies = (await store.listNotes("2")).notes.map((n) => n.body);
const want = ["T-lost-reply", "T-retry", "T-dropped", "T-caller", "T-plain"];
check(bodies.join("|") === want.join("|"), `the notes read back as ${JSON.stringify(bodies)}`);
console.log("tracker: a note that landed under a lost reply, a dropped connection or a caller's retry is written once");
JS

bun "$tmp/files.mjs" "$here" "$tmp" || exit 1
bun "$tmp/itsaplan.mjs" "$here" || exit 1
echo "failed write (FR-110): files leave nothing behind; tracker retries land once"
