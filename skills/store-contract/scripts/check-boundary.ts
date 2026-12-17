#!/usr/bin/env bun
/**
 * Boundary check for the skills that write store objects. A finished step leaves its store record; a run
 * that skipped the record fails here. Reads through the store contract; writes nothing.
 *
 *   check-boundary.ts --skill ck-deliver --feature-dir <specs/feature>   (files, not the store)
 *   check-boundary.ts --skill ck-ship|tasks-to-mvp|skill-evolution|conductor --item <nodeId> [--state <state>]
 *   Every label on the item and its direct children, and the state if given, must be in the vocabulary (store contract, section 6). [--store files --store-dir DIR | --store itsaplan ...]
 *
 * Rules:
 *   ck-ship           the item's title names its FR id; a note starts "Oracle:"; a note starting "Done:" needs a "Merged:" note
 *   tasks-to-mvp      the item has a note starting "Verification:" and one starting "Review:"
 *   skill-evolution   the cycle has at least one child labelled evolve-fact, and a note starting "Result:"
 *   conductor         every role-turn comment has the head [role:][run:][seq:], no two share a run and seq (C5, C6);
 *                     a note starting "Done:" needs a "Merged:" note, or a "Done test:" and a "Result:" note (C11)
 * Exit 0: the record is complete. Exit 1: a defect. Exit 2: the store or the item could not be read.
 */
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { StoreError } from "./common.js";
// study-store.js is still JavaScript (converted in T-013), so TypeScript has no types for this import yet.
import { openStore } from "./study-store.js";
import { loadVocabulary } from "./vocabulary.js";

// The node and note records the store lists, and the reads this check makes (store contract, section 3).
interface NodeRecord {
  id: string | number | null;
  identifier?: string | null;
  title: string;
  parent?: string | number | null;
  state?: string | null;
  labels?: (string | null)[] | null;
}
interface NoteRecord {
  body: string;
}
interface BoundaryStore {
  describe(): string;
  readNode(id: string): Promise<NodeRecord>;
  listNodes(query?: { parent?: string; labels?: string[] }): Promise<{ complete: boolean; nodes: NodeRecord[] }>;
  listNotes(id: string): Promise<{ complete: boolean; notes: NoteRecord[] }>;
}

// FR-108: the tracker is reached through the store daemon, which holds the key; this CLI reads none.
function daemonStore(project: string, base: string | undefined) {
  if (!project || !base) throw new StoreError("the itsaplan store needs a project and a base (the origin)");
  const home = process.env.CKSTACK_DAEMON_HOME ?? path.join(os.homedir(), ".ckstack", "store-daemon");
  const config = path.join(home, "config.json");
  const port: number = fs.existsSync(config) ? (JSON.parse(fs.readFileSync(config, "utf8")).port ?? 47964) : 47964;
  const tokenFile = path.join(home, "token");
  const token = fs.existsSync(tokenFile) ? fs.readFileSync(tokenFile, "utf8").trim() : "";
  const call = async (tool: string, args: Record<string, unknown>): Promise<any> => {
    const response = await fetch(`http://127.0.0.1:${port}/mcp`, {
      method: "POST",
      headers: { "content-type": "application/json", accept: "application/json", authorization: `Bearer ${token}` },
      body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: tool, arguments: { ...args, store: { kind: "itsaplan", project, base } } } }),
    }).catch((error) => {
      throw new StoreError(`the store daemon is not reachable on 127.0.0.1:${port}: ${(error as Error).message}; start it with bun skills/store-contract/scripts/store-daemon.ts`);
    });
    const reply = await response.json();
    if (reply.error) throw new StoreError(reply.error.message);
    if (reply.result.isError) throw new StoreError(reply.result.content[0].text);
    return JSON.parse(reply.result.content[0].text);
  };
  return {
    kind: "itsaplan",
    describe: () => `itsaplan project ${project}`,
    listNodes: (query: object = {}) => call("store_list_nodes", { ...query }),
    readNode: (id: unknown) => call("store_read_node", { id: String(id) }),
    listNotes: (nodeId: unknown) => call("store_list_notes", { nodeId: String(nodeId) }),
    appendNote: (nodeId: unknown, body: string, opts: { replyTo?: string | null } = {}) => call("store_append_note", { nodeId: String(nodeId), body, replyTo: opts.replyTo ?? null }),
    listDocuments: (query: object = {}) => call("store_list_documents", { ...query }),
    readDocument: (id: unknown) => call("store_read_document", { id: String(id) }),
    writeDocument: (id: unknown, text: string, version: number) => call("store_write_document", { id: String(id), text, version }),
  };
}

const CONTRACT = new URL("../references/store-contract.md", import.meta.url).pathname;

const args = process.argv.slice(2);
const arg = (name: string): string | undefined => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 ? args[i + 1] : undefined;
};
const skill = arg("skill");
const item = arg("item");

// ck-deliver keeps its state in files, not in the store: the checks read the feature folder.
if (skill === "ck-deliver") {
  const dir = arg("feature-dir");
  if (!dir) {
    console.error("usage: check-boundary.ts --skill ck-deliver --feature-dir <specs/feature>");
    process.exit(2);
  }
  const defects: string[] = [];
  const framePath = path.join(dir, "frame.md");
  if (!fs.existsSync(framePath)) {
    defects.push("no frame.md");
  } else {
    const intake = path.join(path.dirname(fileURLToPath(import.meta.url)), "..", "..", "ck-deliver", "scripts", "intake.py");
    const verdict = JSON.parse(execFileSync("python3", [intake, "frame", framePath], { encoding: "utf8" }).trim() || "{}") as {
      missing?: string[];
    };
    for (const m of verdict.missing ?? []) defects.push(`frame: ${m}`);
  }
  const attemptsPath = path.join(dir, "attempts.json");
  if (fs.existsSync(attemptsPath)) {
    const a = JSON.parse(fs.readFileSync(attemptsPath, "utf8")) as { attempts: number; failures?: unknown[] };
    if (!Number.isInteger(a.attempts) || a.attempts > 3) defects.push(`attempts is ${a.attempts}; the budget is 3`);
    if (Array.isArray(a.failures) && a.failures.length !== a.attempts) defects.push("failures do not match the attempt count");
  }
  const packetPath = path.join(dir, "merge-packet.md");
  if (fs.existsSync(packetPath)) {
    const lines = fs.readFileSync(packetPath, "utf8").split("\n");
    const oracle = lines.findIndex((l) => /oracle/i.test(l));
    const gate = lines.findIndex((l) => /\bgates?\b/i.test(l));
    if (oracle < 0) defects.push("merge packet names no oracle");
    else if (gate >= 0 && gate < oracle) defects.push("merge packet puts the gates before the oracle");
  }
  // The Done rule (FR-026): a state given to the record must be in the vocabulary, and done needs the feature
  // branch merged into the default branch, observed in git.
  const state = arg("state");
  if (state !== undefined) {
    if (!loadVocabulary(CONTRACT).allowsState(state)) defects.push(`state "${state}" is not in the store contract's vocabulary`);
    if (state === "done") {
      const branch = arg("branch");
      const repo = arg("repo") ?? ".";
      const into = arg("default") ?? "master";
      if (!branch) {
        defects.push("done needs --branch: the branch the feature merged from");
      } else {
        let merged = true;
        try {
          execFileSync("git", ["-C", repo, "merge-base", "--is-ancestor", branch, into], { stdio: "ignore" });
        } catch {
          merged = false;
        }
        if (!merged) defects.push(`branch ${branch} is not merged into ${into}: done needs the final merge observed`);
      }
    }
  }
  // The tracker record (FR-026): an item needs an Oracle note, and a Done note needs a Merged note (as for ck-ship).
  const itemId = arg("item");
  if (itemId !== undefined) {
    const kindOf = arg("store");
    if (kindOf !== "files" && kindOf !== "itsaplan") {
      defects.push("--item needs a store: --store files --store-dir DIR, or --store itsaplan ...");
    } else {
      let tracker: BoundaryStore;
      try {
        tracker = kindOf === "files" ? await openStore({ kind: kindOf, dir: arg("store-dir") }) : daemonStore(arg("project") ?? "", arg("base"));
      } catch (error) {
        console.error(error instanceof StoreError ? error.message : `cannot open the store: ${(error as Error).message}`);
        process.exit(2);
      }
      const listed = await tracker.listNotes(String(itemId));
      if (!listed.complete) {
        console.error(`cannot certify ${itemId}: the notes read is incomplete`);
        process.exit(2);
      }
      const bodies = listed.notes.map((n) => n.body);
      const has = (re: RegExp): boolean => bodies.some((b) => re.test(b));
      if (!has(/^Oracle:/m)) defects.push(`no Oracle note on ${itemId} (the oracle result)`);
      if (has(/^Done:/m) && !has(/^Merged:/m)) defects.push(`Done is recorded with no Merged note on ${itemId}`);
    }
  }

  if (defects.length) {
    for (const d of defects) console.log(`DEFECT: ${d}`);
    process.exit(1);
  }
  console.log(`ck-deliver record complete in ${dir}`);
  process.exit(0);
}

const RULES = new Set<string>(["ck-ship", "tasks-to-mvp", "skill-evolution", "conductor"]);
if (skill === undefined || !RULES.has(skill) || !item) {
  console.error("usage: check-boundary.ts --skill ck-ship|tasks-to-mvp|skill-evolution --item <nodeId> [--store files --store-dir DIR | --store itsaplan ...]");
  process.exit(2);
}

const kind = arg("store");
if (kind !== "files" && kind !== "itsaplan") {
  console.error("choose a store: --store files --store-dir <folder>, or --store itsaplan --project <key> --base <url>");
  process.exit(2);
}
let store: BoundaryStore;
try {
  store = kind === "files" ? await openStore({ kind, dir: arg("store-dir") }) : daemonStore(arg("project") ?? "", arg("base"));
} catch (error) {
  console.error(error instanceof StoreError ? error.message : `cannot open the store: ${(error as Error).message}`);
  process.exit(2);
}
console.error(`store: ${store.describe()}`);

try {
  const node = await store.readNode(item);
  const listed = await store.listNotes(item);
  if (!listed.complete) {
    console.error(`cannot certify ${item}: the notes read is incomplete`);
    process.exit(2);
  }
  const bodies = listed.notes.map((n) => n.body);
  const has = (re: RegExp): boolean => bodies.some((b) => re.test(b));
  const defects: string[] = [];

  // The vocabulary (store contract, section 6): every label on the item and its direct children, and the state if given.
  const vocab = loadVocabulary(CONTRACT);
  const all = (await store.listNodes()).nodes;
  const labelled = [...all.filter((n) => n.id === String(item)), ...all.filter((n) => n.parent === String(item))];
  for (const n of labelled) {
    for (const label of n.labels ?? []) {
      if (!vocab.allows(label as string)) defects.push(`label "${label}" on ${n.id} is not in the store contract's vocabulary`);
    }
  }
  const state = arg("state");
  if (state !== undefined && !vocab.allowsState(state)) {
    defects.push(`state "${state}" is not in the store contract's vocabulary`);
  }

  if (skill === "ck-ship") {
    if (!/\bFR-\d{3,}\b/.test(node.title)) defects.push("the title names no FR id");
    if (!has(/^Oracle:/m)) defects.push("no Oracle note (the oracle result)");
    if (has(/^Done:/m) && !has(/^Merged:/m)) defects.push("Done is recorded with no Merged note");
  }
  if (skill === "tasks-to-mvp") {
    if (!has(/^Verification:/m)) defects.push("no Verification note");
    if (!has(/^Review:/m)) defects.push("no Review note");
  }
  if (skill === "conductor") {
    const turns = bodies.filter((b) => b.startsWith("[role:"));
    const heads = new Set<string>();
    for (const b of turns) {
      const m = /^\[role:[^\]]+\]\[run:([^\]]+)\]\[seq:(\d+)\]/.exec(b);
      if (!m) {
        defects.push(`a role turn has no complete [role][run][seq] head: "${b.slice(0, 40)}"`);
        continue;
      }
      const key = `${m[1]}/${m[2]}`;
      if (heads.has(key)) defects.push(`a duplicate role turn for run ${m[1]} seq ${m[2]}`);
      heads.add(key);
    }
    if (has(/^Done:/m) && !has(/^Merged:/m) && !(has(/^Done test:/m) && has(/^Result:/m))) {
      defects.push("Done is recorded with no Merged note and no Done test and Result");
    }
  }
  if (skill === "skill-evolution") {
    const children = (await store.listNodes({ parent: String(item), labels: ["evolve-fact"] })).nodes;
    if (children.length === 0) defects.push("no fact items (child labelled evolve-fact)");
    if (!has(/^Result:/m)) defects.push("no Result note");
  }

  if (defects.length) {
    for (const d of defects) console.log(`DEFECT: ${d}`);
    process.exit(1);
  }
  console.log(`${skill} record complete for ${item}`);
} catch (error) {
  console.error(`cannot read the store: ${(error as Error).message}`);
  process.exit(2);
}
