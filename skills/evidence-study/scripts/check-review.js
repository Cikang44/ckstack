#!/usr/bin/env node
/**
 * Boundary check for study-review: a finished review leaves a [REVIEW] node under the study root,
 * with a verdict note and a "Not checked" note. Reads through the store contract; writes nothing.
 *
 *   check-review.js --root <studyNodeId> [--store files --store-dir DIR | --store itsaplan --project KEY --base URL]
 *
 * An itsaplan store is read through the store daemon (FR-108), which holds the project's key; this CLI reads no key.
 *
 * Exit 0: the review is stored. Exit 1: it is not. Exit 2: the store could not be read.
 */
import { existsSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { openStore, StoreError } from "../../store-contract/scripts/study-store.ts";

const args = process.argv.slice(2);
const arg = (name) => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 ? args[i + 1] : undefined;
};

const root = arg("root");
if (!root) {
  console.error("usage: check-review.js --root <studyNodeId> [--store files --store-dir DIR | --store itsaplan ...]");
  process.exit(2);
}

const kind = arg("store");
if (kind !== "files" && kind !== "itsaplan") {
  console.error("choose a store: --store files --store-dir <folder>, or --store itsaplan --project <key> --base <url>");
  process.exit(2);
}

// FR-108: the tracker is reached through the store daemon, which holds the project's key. This CLI names and reads no key.
function daemonStore(project, base) {
  if (!project || !base) throw new Error("the itsaplan store needs --project and --base (the origin)");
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
      throw new Error(`the store daemon is not reachable on 127.0.0.1:${port}: ${error.message}; start it with bun skills/store-contract/scripts/store-daemon.ts`);
    });
    const reply = await response.json();
    if (reply.error) throw new Error(reply.error.message);
    if (!reply.result) throw new Error("the store daemon sent no result");
    if (reply.result.isError) throw new Error(reply.result.content[0].text);
    return JSON.parse(reply.result.content[0].text);
  };
  return {
    kind: "itsaplan",
    describe: () => `itsaplan project ${project}`,
    listNodes: (query = {}) => call("store_list_nodes", { ...query }),
    listNotes: (nodeId) => call("store_list_notes", { nodeId: String(nodeId) }),
  };
}

let store;
try {
  store = kind === "files" ? await openStore({ kind, dir: arg("store-dir") }) : daemonStore(arg("project"), arg("base"));
} catch (error) {
  console.error(error instanceof StoreError ? error.message : `cannot open the store: ${error.message}`);
  process.exit(2);
}
console.error(`store: ${store.describe()}`);

try {
  const reviews = (await store.listNodes()).nodes.filter((n) => n.parent === String(root) && n.title.startsWith("[REVIEW]"));
  if (reviews.length === 0) {
    console.log(`DEFECT: no [REVIEW] node under study ${root}`);
    process.exit(1);
  }
  const bodies = [];
  for (const review of reviews) {
    const listed = await store.listNotes(review.id);
    if (!listed.complete) {
      console.error(`cannot certify ${review.id}: the notes read is incomplete`);
      process.exit(2);
    }
    bodies.push(...listed.notes.map((n) => n.body));
  }
  const missing = [];
  if (!bodies.some((b) => /^Verdict:/m.test(b))) missing.push("a Verdict note");
  if (!bodies.some((b) => /^Not checked:/m.test(b))) missing.push("a Not checked note");
  if (missing.length) {
    console.log(`DEFECT: the [REVIEW] node has no ${missing.join(" and no ")}`);
    process.exit(1);
  }
  console.log(`review stored: ${reviews.length} [REVIEW] node(s) under study ${root}, with a verdict and a Not checked note`);
} catch (error) {
  console.error(`cannot read the store: ${error.message}`);
  process.exit(2);
}
