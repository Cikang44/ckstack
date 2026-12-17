/**
 * Routing, the lead's queue, and returns (S-007; FR-111, FR-114). `routeTask` appends a routing note to a task's store node,
 * starting the task or queuing it under the lead's leadTaskLimit. `promoteTask` starts the oldest queued task of a lead when a
 * slot is free. `recordReturn` writes a worker's return into the lead's inbox folder under the daemon home. All run in the
 * daemon, after the Valibot checks of their arguments in store-tools.ts, so every name reaches a path only once it has been checked.
 *
 * A task is a store node, and its id is the taskId; a [Tn.m] tag is for people. A route is the note
 * `routed: worker=<workerId> lead=<leadId> specialty=<name> state=<running|queued>`. The latest route decides the state; a
 * route with no state, from before the queue, is running. The first route sets the owning lead; the current worker is the
 * worker of the latest route. A task is running when its latest route is running, it is not Canceled, and no return for it
 * was written after that route. A return is the file `<taskId>--<taskState>--<first 12 hex of SHA-256 of the text>.md`
 * in `<home>/inbox/<leadId>/`. It is written to a temporary file and hard-linked into place, so it is whole or absent,
 * and a second file with the same name is a repeat, not a second record. A held return's file opens with `hold: <reason>`
 * and a blank line; the hash is of the text alone. A queued task's return is refused until it is promoted. A different text
 * for the same task and state is a reply (FR-113): its file opens with frontmatter, `---`, `replyTo: <the first return's file>`,
 * `---` and a blank line, then the body as above. The first return's file is never changed.
 */
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import type { Store } from "./study-store.js";

export const TASK_STATES = ["done", "failed", "held"] as const;
export const HOLD_REASONS = ["usage-limit", "sign-in", "server-busy", "agent-restarting"] as const;
/** The most tasks a lead runs at once, when config.json names no leadTaskLimit. */
export const DEFAULT_LEAD_TASK_LIMIT = 4;

/** The daemon's home: CKSTACK_DAEMON_HOME, or ~/.ckstack/store-daemon. */
export function daemonHome(): string {
  return process.env.CKSTACK_DAEMON_HOME ?? path.join(os.homedir(), ".ckstack", "store-daemon");
}

/** The most tasks a lead runs at once: config.json's leadTaskLimit, a whole number of 1 or more. Read on each call. */
export function leadTaskLimit(): number {
  const file = path.join(daemonHome(), "config.json");
  const raw = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, "utf8")) : {};
  const limit = raw.leadTaskLimit ?? DEFAULT_LEAD_TASK_LIMIT;
  if (!Number.isInteger(limit) || limit < 1) throw new Error(`leadTaskLimit in ${file} must be a whole number, 1 or more`);
  return limit;
}

interface Route { worker: string; lead: string; specialty: string; state: "running" | "queued"; at: number }
const ROUTE = /^routed: worker=([A-Za-z0-9_-]{1,64}) lead=([A-Za-z0-9_-]{1,64}) specialty=([a-z-]+)(?: state=(running|queued))?$/m;
/** A return file's name. The task id is what precedes the state and hash, so an id that holds "--" still matches. */
const RETURN_FILE = /^(.+)--(done|failed|held)--[0-9a-f]{12}\.md$/;
/** A reply's frontmatter, which names the first return's file. */
const REPLY_HEAD = /^---\nreplyTo: ([^\n]+)\n---\n\n/;

interface Task { id: string; canceled: boolean; routes: Route[] }

/** The routes in a node's notes, in order. A note's time is its createdAt; an unknown time counts as the earliest. */
function routesOf(notes: readonly { body: string; createdAt: string | null }[]): Route[] {
  return notes.flatMap((n) => {
    const m = ROUTE.exec(n.body);
    return m ? [{ worker: m[1], lead: m[2], specialty: m[3], state: m[4] === "queued" ? "queued" : "running", at: Date.parse(n.createdAt ?? "") || 0 }] : [];
  });
}

/** The task's state and its routes, in order. A store that is not read whole is refused: a route it missed could change the owner. */
async function taskAndRoutes(store: Store, taskId: string): Promise<{ state: string | null; routes: Route[] }> {
  const nodes = await store.listNodes();
  if (!nodes.complete) throw new Error("the store's nodes were not all read, so the task cannot be checked");
  const node = nodes.nodes.find((n) => n.id === taskId);
  if (!node) throw new Error(`no task ${taskId} in the store`);
  const notes = await store.listNotes(taskId);
  if (!notes.complete) throw new Error(`the notes of ${taskId} were not all read, so its routes cannot be checked`);
  return { state: node.state ?? null, routes: routesOf(notes.notes) };
}

/** Every node with its routes, in store order. A store not read whole is refused: a task it missed could be running. */
async function allTasks(store: Store): Promise<Task[]> {
  const nodes = await store.listNodes();
  if (!nodes.complete) throw new Error("the store's nodes were not all read, so the lead's tasks cannot be counted");
  const tasks: Task[] = [];
  for (const node of nodes.nodes) {
    const notes = await store.listNotes(node.id);
    if (!notes.complete) throw new Error(`the notes of ${node.id} were not all read, so its routes cannot be counted`);
    tasks.push({ id: node.id, canceled: node.state === "canceled", routes: routesOf(notes.notes) });
  }
  return tasks;
}

/** The time each task's latest return was written: the modified time of its file in the lead's inbox folder. */
function returnTimes(leadId: string): Map<string, number> {
  const dir = path.join(daemonHome(), "inbox", leadId);
  const times = new Map<string, number>();
  if (!fs.existsSync(dir)) return times;
  for (const file of fs.readdirSync(dir)) {
    const m = RETURN_FILE.exec(file);
    if (m) times.set(m[1], Math.max(fs.statSync(path.join(dir, file)).mtimeMs, times.get(m[1]) ?? 0));
  }
  return times;
}

/** The first return a reply corrects, from the reply's frontmatter; null for a first return. A target must be a return's file name. */
function replyTargetOf(file: string): string | null {
  const target = REPLY_HEAD.exec(fs.readFileSync(file, "utf8"))?.[1];
  return target !== undefined && RETURN_FILE.test(target) ? target : null;
}

/** The first return of a task and state: its file that is not a reply. Undefined when none is written yet. */
function firstReturnOf(dir: string, taskId: string, taskState: string): string | undefined {
  return fs.readdirSync(dir).sort().find((file) => {
    const m = RETURN_FILE.exec(file);
    return m !== null && m[1] === taskId && m[2] === taskState && replyTargetOf(path.join(dir, file)) === null;
  });
}

export interface ReturnEntry { file: string; taskId: string; taskState: string; replyTo: string | null }

/** The returns in a lead's inbox folder, by file name. replyTo is the first return a reply corrects, null for a first return. The lead's listing (inbox_list, S-008) shows these. */
export function listReturns(leadId: string): ReturnEntry[] {
  const dir = path.join(daemonHome(), "inbox", leadId);
  if (!fs.existsSync(dir)) return [];
  return fs.readdirSync(dir).sort().flatMap((file) => {
    const m = RETURN_FILE.exec(file);
    return m ? [{ file, taskId: m[1], taskState: m[2], replyTo: replyTargetOf(path.join(dir, file)) }] : [];
  });
}

const latest = (t: Task) => t.routes.at(-1);
const ownedBy = (t: Task, leadId: string) => t.routes[0]?.lead === leadId;

/** Running: the latest route is running, the task is not Canceled, and no return was written after that route. */
function isRunning(t: Task, returned: Map<string, number>): boolean {
  const route = latest(t);
  if (route === undefined || route.state !== "running" || t.canceled) return false;
  const at = returned.get(t.id);
  return at === undefined || at < route.at;
}

export interface RouteArgs { taskId: string; leadId: string; workerId: string; specialty: string }
export interface ReturnArgs { workerId: string; taskId: string; taskState: (typeof TASK_STATES)[number]; text: string; reason?: (typeof HOLD_REASONS)[number] }

/** Routes a task to a worker under a lead. Refused: a missing or Canceled task, and a lead other than the task's owner. A route made while the lead already runs leadTaskLimit tasks is queued. */
export async function routeTask(store: Store, a: RouteArgs) {
  const { state, routes } = await taskAndRoutes(store, a.taskId);
  if (state === "canceled") throw new Error(`task ${a.taskId} is Canceled, so it cannot be routed`);
  const owner = routes[0]?.lead;
  if (owner !== undefined && owner !== a.leadId) throw new Error(`task ${a.taskId} belongs to lead ${owner}, so lead ${a.leadId} cannot route it`);
  const returned = returnTimes(a.leadId);
  const busy = (await allTasks(store)).filter((t) => t.id !== a.taskId && ownedBy(t, a.leadId) && isRunning(t, returned)).length;
  const queued = busy >= leadTaskLimit();
  await store.appendNote(a.taskId, `routed: worker=${a.workerId} lead=${a.leadId} specialty=${a.specialty} state=${queued ? "queued" : "running"}`);
  return { started: !queued, queued };
}

/** Starts the oldest queued task of a lead when a slot is free: appends its routing note with state=running. Returns its taskId, or null when no slot is free or nothing is queued. */
export async function promoteTask(store: Store, leadId: string): Promise<string | null> {
  const tasks = await allTasks(store);
  const returned = returnTimes(leadId);
  const owned = tasks.filter((t) => ownedBy(t, leadId));
  if (owned.filter((t) => isRunning(t, returned)).length >= leadTaskLimit()) return null;
  const queued = owned
    .filter((t) => !t.canceled && latest(t)?.state === "queued")
    .sort((x, y) => (latest(x)?.at ?? 0) - (latest(y)?.at ?? 0));
  const next = queued[0];
  const route = next && latest(next);
  if (next === undefined || route === undefined) return null;
  await store.appendNote(next.id, `routed: worker=${route.worker} lead=${route.lead} specialty=${route.specialty} state=running`);
  return next.id;
}

/** Records a return for a task whose current worker is the caller. A held return needs a reason; a done or failed one takes none. A queued task's return is refused. */
export async function recordReturn(store: Store, a: ReturnArgs) {
  if (a.taskState === "held" && a.reason === undefined) throw new Error("a held return needs a reason");
  if (a.taskState !== "held" && a.reason !== undefined) throw new Error("only a held return takes a reason");
  const { routes } = await taskAndRoutes(store, a.taskId);
  const current = routes.at(-1);
  if (current === undefined || current.worker !== a.workerId) throw new Error(`task ${a.taskId} is not routed to worker ${a.workerId}, so its return is refused`);
  if (current.state === "queued") throw new Error(`task ${a.taskId} is queued, so its return is refused until it is promoted`);
  const lead = routes[0].lead;
  const hash = crypto.createHash("sha256").update(a.text).digest("hex").slice(0, 12);
  const name = `${a.taskId}--${a.taskState}--${hash}.md`;
  const dir = path.join(daemonHome(), "inbox", lead);
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
  // Nothing from here to the link awaits, so no other return can land between the look for the first return and the link.
  const first = firstReturnOf(dir, a.taskId, a.taskState);
  const replyTo = first === undefined || first === name ? null : first;
  const body = a.reason === undefined ? a.text : `hold: ${a.reason}\n\n${a.text}`;
  const tmp = path.join(dir, `.${crypto.randomBytes(8).toString("hex")}.tmp`);
  fs.writeFileSync(tmp, replyTo === null ? body : `---\nreplyTo: ${replyTo}\n---\n\n${body}`, { mode: 0o600, flag: "wx" });
  try {
    fs.linkSync(tmp, path.join(dir, name)); // fails if the name exists, so a record is never replaced
    return { leadId: lead, file: name, repeat: false, replyTo };
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code !== "EEXIST") throw error;
    return { leadId: lead, file: name, repeat: true };
  } finally {
    fs.rmSync(tmp, { force: true });
  }
}
