#!/usr/bin/env bun
/**
 * Reads and writes the run record of ck-deliver in the session's store, for sliceloop.py (FR-140 to FR-142).
 * One node per slice, one note per step. The nodes are created by the orchestrator.
 *
 *   record.ts append --node <id>      the note's text is read from stdin
 *   record.ts notes  --node <id>
 *   record.ts report --run-node <id>  every child of the run node, with its notes
 *   and: --store files --store-dir <folder> | --store itsaplan --project <key> --base <origin>
 */
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { openStore } from "../../store-contract/scripts/study-store.js";

const args = process.argv.slice(2);
const arg = (name: string): string | undefined => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 ? args[i + 1] : undefined;
};

function fail(message: string): never {
  console.error(message);
  process.exit(2);
}

// FR-108: the tracker is reached through the store daemon, which holds the key.
function daemonStore(project: string | undefined, base: string | undefined) {
  if (!project || !base) fail("the itsaplan store needs --project and --base");
  const home = process.env.CKSTACK_DAEMON_HOME ?? path.join(os.homedir(), ".ckstack", "store-daemon");
  const read = (name: string): string => (fs.existsSync(path.join(home, name)) ? fs.readFileSync(path.join(home, name), "utf8") : "");
  const port: number = JSON.parse(read("config.json") || "{}").port ?? 47964;
  const call = async (tool: string, params: Record<string, unknown>): Promise<any> => {
    const response = await fetch(`http://127.0.0.1:${port}/mcp`, {
      method: "POST",
      headers: { "content-type": "application/json", accept: "application/json", authorization: `Bearer ${read("token").trim()}` },
      body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: tool, arguments: { ...params, store: { kind: "itsaplan", project, base } } } }),
    });
    const reply: any = await response.json();
    if (reply.error) throw new Error(reply.error.message);
    if (reply.result.isError) throw new Error(reply.result.content[0].text);
    return JSON.parse(reply.result.content[0].text);
  };
  return {
    readNode: (id: string) => call("store_read_node", { id }),
    listNodes: (query: { parent: string }) => call("store_list_nodes", query),
    listNotes: (nodeId: string) => call("store_list_notes", { nodeId }),
    appendNote: (nodeId: string, body: string) => call("store_append_note", { nodeId, body, replyTo: null }),
  };
}

async function main(): Promise<void> {
  const kind = arg("store");
  if (kind !== "files" && kind !== "itsaplan") fail("choose a store: --store files --store-dir <folder>, or --store itsaplan --project <key> --base <origin>");
  if (kind === "files" && !arg("store-dir")) fail("the files store needs --store-dir");
  const store: any = kind === "files" ? await openStore({ kind, dir: arg("store-dir") }) : daemonStore(arg("project"), arg("base"));

  const notes = async (nodeId: string): Promise<string[]> => {
    const listed = await store.listNotes(nodeId);
    if (!listed.complete) throw new Error(`the note list of ${nodeId} is incomplete`);
    return listed.notes.map((n: { body: string }) => n.body);
  };

  const command = args[0];
  const node = arg(command === "report" ? "run-node" : "node");
  if (!node) fail("name the node: --node <id>, or --run-node <id> for a report");
  await store.readNode(node); // a note on a node that is not there would be written and never read

  if (command === "append") {
    await store.appendNote(node, await Bun.stdin.text());
    console.log("{}");
  } else if (command === "notes") {
    console.log(JSON.stringify({ notes: await notes(node) }));
  } else if (command === "report") {
    const listed = await store.listNodes({ parent: node });
    if (!listed.complete) fail("the node list is incomplete");
    const slices = [];
    for (const n of listed.nodes) slices.push({ title: n.title, notes: await notes(String(n.id)) });
    console.log(JSON.stringify({ slices }));
  } else {
    fail("commands: append, notes, report");
  }
}

main().catch((error: Error) => fail(error.message));
