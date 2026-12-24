#!/usr/bin/env bash
# Oracle for the inbox's column writes: a route moves its task to in-progress (started) or todo (queued), a promotion moves the
# promoted task to in-progress, and a cancel moves the task to canceled. A return leaves the column unchanged. A store that
# cannot move a node (a files store) still routes, so the column write is skipped there. The store is in memory.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd -W 2>/dev/null || pwd)"
. "$here/scripts/lib/testenv.sh"
tmp="$(tmpdir)"
trap 'rm -rf "$tmp"' EXIT
echo '{"leadTaskLimit": 1}' > "$tmp/config.json"
cat > "$tmp/column.mjs" <<'JS'
import path from "node:path";
import { pathToFileURL } from "node:url";
const [repo, home] = process.argv.slice(2);
process.env.CKSTACK_DAEMON_HOME = home;
const inbox = await import(pathToFileURL(path.join(repo, "skills/store-contract/scripts/inbox.ts")).href);
let fails = 0;
const expect = (name, ok) => { if (ok) console.log(`ok   ${name}`); else { console.log(`FAIL ${name}`); fails += 1; } };

const nodes = new Map(); const notes = new Map(); const moves = [];
for (const id of ["T1", "T2", "T3"]) nodes.set(id, { id, title: `[TASK] ${id}`, parent: null, state: null });
const memory = {
  async listNodes() { return { nodes: [...nodes.values()], complete: true }; },
  async listNotes(id) { return { notes: notes.get(String(id)) ?? [], complete: true }; },
  async appendNote(id, body) { const arr = notes.get(String(id)) ?? []; arr.push({ body, createdAt: new Date().toISOString() }); notes.set(String(id), arr); return { id: `n${arr.length}` }; },
  async setState(id, state) { moves.push([String(id), state]); nodes.get(String(id)).state = state; },
};
const filesLike = { listNodes: memory.listNodes, listNotes: memory.listNotes, appendNote: memory.appendNote };

const route = (store, taskId, workerId) => inbox.routeTask(store, { taskId, leadId: "L", workerId, specialty: "qa" });
const started = await route(memory, "T1", "W1");
expect("a route with a free slot starts the task, and moves it to in-progress", started.started === true && moves.some(([id, s]) => id === "T1" && s === "in-progress"));
const queued = await route(memory, "T2", "W2");
expect("a route above the limit queues the task, and moves it to todo", queued.queued === true && moves.some(([id, s]) => id === "T2" && s === "todo"));
const before = moves.length;
expect("a promote with the slot full starts nothing and moves nothing", (await inbox.promoteTask(memory, "L")) === null && moves.length === before);
await inbox.cancelTask(memory, { taskId: "T1", leadId: "L" });
expect("a cancel moves the task to canceled", moves.some(([id, s]) => id === "T1" && s === "canceled"));
const promoted = await inbox.promoteTask(memory, "L");
expect("after the cancel frees the slot, promote starts T2 and moves it to in-progress", promoted === "T2" && moves.some(([id, s]) => id === "T2" && s === "in-progress"));
let filesOk = true;
try { await route(filesLike, "T3", "W3"); } catch { filesOk = false; }
expect("a store that cannot move a node still routes, with no column write", filesOk && !nodes.get("T3").state);
process.exit(fails === 0 ? 0 : 1);
JS
if bun "$tmp/column.mjs" "$here" "$tmp"; then echo "inbox column writes: green"; exit 0; fi
echo "inbox column writes: failed"; exit 1
