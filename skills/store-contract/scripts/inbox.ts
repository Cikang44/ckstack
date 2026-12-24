/**
 * Routing, the lead's queue, and returns (S-007; FR-111, FR-114). `routeTask` appends a routing note to a task's store node,
 * starting the task or queuing it under the lead's leadTaskLimit. `promoteTask` starts the oldest queued task of a lead when a
 * slot is free. `recordReturn` writes a worker's return into the lead's inbox folder under the daemon home. All run in the
 * daemon, after the Valibot checks of their arguments in store-tools.ts, so every name reaches a path only once it has been checked.
 * Listing and waiting (S-008): `tasksOf` lists a worker's tasks, `listPage` pages a lead's returns, and `waitForReturns` re-reads
 * the lead's inbox every 500 ms until each watched task has a return. The command line (`inbox.ts tasks|list|wait`) calls those
 * tools through the daemon, with the daemon's token and the declared names.
 * Reading and acknowledging (S-009; FR-112): `readReturn` returns a return's text and changes nothing. `ackReturn` marks a return
 * read, once the store note that recorded it is on the return's task node. A return is unread until then. The read state is
 * `.read.json` in the lead's folder, rewritten whole under the folder lock, so it survives a restart; the daemon keeps none in memory.
 * Archive and restore (S-008; FR-112): `archiveInbox` moves the lead's inbox folder to `<home>/inbox-archive/<leadId>/`, and refuses
 * while any return in it is unread; `restoreInbox` moves it back. Both run under the folder's lock, and nothing is deleted.
 *
 * Controls (S-013; FR-117): `cancelTask` appends `cancelled by=<leadId>` to a task's node, `setDue` appends `due=<ISO date>`, and a
 * reassign is a second route by the owner (routeTask). Only the owning lead cancels, sets a due date, or routes the task. A cancelled
 * task is listed to no worker and by the default wait, its slot is free, and a return for it and a route to it are refused. The
 * wait marks a pending entry overdue once its task's due date has passed.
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
/** A cancel note names the lead that cancelled; a due note carries the date. The latest of each decides. */
const CANCEL = /^cancelled by=([A-Za-z0-9_-]{1,64})$/m;
const DUE = /^due=(\S+)$/m;
/** A due date: an ISO date, or a date and time. The tool checks a date against it before any note is written. */
export const ISO_DATE = /^\d{4}-\d{2}-\d{2}(?:T[0-9:.]+(?:Z|[+-][0-9:]+)?)?$/;
/** A return file's name. The task id is what precedes the state and hash, so an id that holds "--" still matches. */
const RETURN_FILE = /^(.+)--(done|failed|held)--[0-9a-f]{12}\.md$/;
/** A reply's frontmatter, which names the first return's file. */
const REPLY_HEAD = /^---\nreplyTo: ([^\n]+)\n---\n\n/;

interface Task { id: string; canceled: boolean; routes: Route[]; due: string | null }

/** The routes in a node's notes, in order. A note's time is its createdAt; an unknown time counts as the earliest. */
function routesOf(notes: readonly { body: string; createdAt: string | null }[]): Route[] {
  return notes.flatMap((n) => {
    const m = ROUTE.exec(n.body);
    return m ? [{ worker: m[1], lead: m[2], specialty: m[3], state: m[4] === "queued" ? "queued" : "running", at: Date.parse(n.createdAt ?? "") || 0 }] : [];
  });
}

/** A task from its node's state and its notes: its routes; whether it is cancelled (its state is canceled, or its latest cancel note says so); its latest due date. */
function taskOf(id: string, state: string | null | undefined, notes: readonly { body: string; createdAt: string | null }[]): Task {
  const latestOf = (re: RegExp) => notes.flatMap((n) => { const m = re.exec(n.body); return m ? [m[1]] : []; }).at(-1);
  return { id, canceled: state === "canceled" || latestOf(CANCEL) !== undefined, routes: routesOf(notes), due: latestOf(DUE) ?? null };
}

/** The task with its routes. A store that is not read whole is refused: a route it missed could change the owner. */
async function taskAndRoutes(store: Store, taskId: string): Promise<Task> {
  const nodes = await store.listNodes();
  if (!nodes.complete) throw new Error("the store's nodes were not all read, so the task cannot be checked");
  const node = nodes.nodes.find((n) => n.id === taskId);
  if (!node) throw new Error(`no task ${taskId} in the store`);
  const notes = await store.listNotes(taskId);
  if (!notes.complete) throw new Error(`the notes of ${taskId} were not all read, so its routes cannot be checked`);
  return taskOf(taskId, node.state, notes.notes);
}

/** Every node with its routes, in store order. A store not read whole is refused: a task it missed could be running. */
async function allTasks(store: Store): Promise<Task[]> {
  const nodes = await store.listNodes();
  if (!nodes.complete) throw new Error("the store's nodes were not all read, so the lead's tasks cannot be counted");
  const tasks: Task[] = [];
  for (const node of nodes.nodes) {
    const notes = await store.listNotes(node.id);
    if (!notes.complete) throw new Error(`the notes of ${node.id} were not all read, so its routes cannot be counted`);
    tasks.push(taskOf(node.id, node.state, notes.notes));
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

export interface ReturnEntry { file: string; taskId: string; taskState: string; replyTo: string | null; state: "unread" | "read" }

/** The lead's read state, in `.read.json` in its folder: the file names of the returns it has acknowledged. A return not in it is unread. Read on each call. */
const READ_STATE = ".read.json";
function readStateOf(dir: string): Set<string> {
  const file = path.join(dir, READ_STATE);
  return new Set(fs.existsSync(file) ? (JSON.parse(fs.readFileSync(file, "utf8")) as string[]) : []);
}

/** The returns in a lead's inbox folder, by file name. replyTo is the first return a reply corrects, null for a first return; state is read once the return is acknowledged. The lead's listing (inbox_list, S-008) shows these. */
export function listReturns(leadId: string): ReturnEntry[] {
  const dir = path.join(daemonHome(), "inbox", leadId);
  if (!fs.existsSync(dir)) return [];
  const read = readStateOf(dir);
  return fs.readdirSync(dir).sort().flatMap((file): ReturnEntry[] => {
    const m = RETURN_FILE.exec(file);
    return m ? [{ file, taskId: m[1], taskState: m[2], replyTo: replyTargetOf(path.join(dir, file)), state: read.has(file) ? "read" : "unread" }] : [];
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
export interface CancelArgs { taskId: string; leadId: string }
export interface DueArgs { taskId: string; leadId: string; due: string }
export interface ReturnArgs { workerId: string; taskId: string; taskState: (typeof TASK_STATES)[number]; text: string; reason?: (typeof HOLD_REASONS)[number] }

/** Routes a task to a worker under a lead. Refused: a missing or cancelled task, and a lead other than the task's owner. A second route by the owner reassigns the task to its new worker. A route made while the lead already runs leadTaskLimit tasks is queued. */
/** The profiles folder: one file per specialty, the role a worker is briefed for. A specialty without one cannot be routed. */
export const PROFILES_DIR = path.resolve(import.meta.dir, "..", "profiles");
/** A specialty is routable only when its profile exists and names it, so a worker is never started without its role. */
export function hasProfile(specialty: string): boolean {
  if (!/^[a-z-]+$/.test(specialty)) return false;
  const file = path.join(PROFILES_DIR, `${specialty}.md`);
  if (!fs.existsSync(file)) return false;
  // \r?\n: with core.autocrlf the profile files have CRLF on Windows, and the first line would keep a \r.
  return fs.readFileSync(file, "utf8").split(/\r?\n/, 1)[0] === `# Profile: ${specialty}`;
}

/** Moves a task's board column to its state's column. Only a store that can move a node does; a files store has no columns, so it skips this. */
async function setColumn(store: Store, taskId: string, state: "todo" | "in-progress" | "canceled"): Promise<void> {
  if ("setState" in store) await store.setState(taskId, state);
}

export async function routeTask(store: Store, a: RouteArgs) {
  const task = await taskAndRoutes(store, a.taskId);
  if (task.canceled) throw new Error(`task ${a.taskId} is cancelled, so it cannot be routed`);
  const owner = task.routes[0]?.lead;
  if (owner !== undefined && owner !== a.leadId) throw new Error(`task ${a.taskId} belongs to lead ${owner}, so lead ${a.leadId} cannot route it`);
  if (!hasProfile(a.specialty)) throw new Error(`specialty ${a.specialty} has no profile in store-contract/profiles, so no worker can be briefed for it`);
  const returned = returnTimes(a.leadId);
  const busy = (await allTasks(store)).filter((t) => t.id !== a.taskId && ownedBy(t, a.leadId) && isRunning(t, returned)).length;
  const queued = busy >= leadTaskLimit();
  await store.appendNote(a.taskId, `routed: worker=${a.workerId} lead=${a.leadId} specialty=${a.specialty} state=${queued ? "queued" : "running"}`);
  await setColumn(store, a.taskId, queued ? "todo" : "in-progress");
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
  await setColumn(store, next.id, "in-progress");
  return next.id;
}

/** Cancels a task its owning lead routed: appends `cancelled by=<leadId>` to its node. A cancelled task holds no slot and is listed to no worker. A task already cancelled gets no second note. Refused: a missing task, a task with no route, and a lead other than the owner. */
export async function cancelTask(store: Store, a: CancelArgs) {
  const task = await taskAndRoutes(store, a.taskId);
  requireOwner(task, a.leadId, "cancel");
  if (!task.canceled) {
    await store.appendNote(a.taskId, `cancelled by=${a.leadId}`);
    await setColumn(store, a.taskId, "canceled");
  }
  return { taskId: a.taskId, canceled: true };
}

/** Sets a task's due date for its owning lead: appends `due=<date>` to its node. The latest due note decides. Refused as cancelTask is. */
export async function setDue(store: Store, a: DueArgs) {
  if (Number.isNaN(Date.parse(a.due))) throw new Error(`due ${a.due} is not a real date, so task ${a.taskId} is not changed`);
  requireOwner(await taskAndRoutes(store, a.taskId), a.leadId, "set the due date of");
  await store.appendNote(a.taskId, `due=${a.due}`);
  return { taskId: a.taskId, due: a.due };
}

/** Only the owning lead may act on a task. A task with no route has no owner, so no lead may act on it. */
function requireOwner(task: Task, leadId: string, verb: string): void {
  const owner = task.routes[0]?.lead;
  if (owner === undefined) throw new Error(`task ${task.id} has no route, so no lead owns it, and lead ${leadId} cannot ${verb} it`);
  if (owner !== leadId) throw new Error(`task ${task.id} belongs to lead ${owner}, so lead ${leadId} cannot ${verb} it`);
}

/** Records a return for a task whose current worker is the caller. A held return needs a reason; a done or failed one takes none. A queued task's return is refused, and a cancelled task's. */
export async function recordReturn(store: Store, a: ReturnArgs) {
  if (a.taskState === "held" && a.reason === undefined) throw new Error("a held return needs a reason");
  if (a.taskState !== "held" && a.reason !== undefined) throw new Error("only a held return takes a reason");
  const { canceled, routes } = await taskAndRoutes(store, a.taskId);
  if (canceled) throw new Error(`task ${a.taskId} is cancelled, so its return is refused`);
  const current = routes.at(-1);
  if (current === undefined || current.worker !== a.workerId) throw new Error(`task ${a.taskId} is not routed to worker ${a.workerId}, so its return is refused`);
  if (current.state === "queued") throw new Error(`task ${a.taskId} is queued, so its return is refused until it is promoted`);
  const lead = routes[0].lead;
  const hash = crypto.createHash("sha256").update(a.text).digest("hex").slice(0, 12);
  const name = `${a.taskId}--${a.taskState}--${hash}.md`;
  const dir = path.join(daemonHome(), "inbox", lead);
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
  // The folder lock keeps the return out of an archive move. Nothing under the lock awaits, so no other return can land between the look for the first return and the link.
  return withFolderLock(dir, () => {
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
  });
}

/** The tasks routed to a worker: every task node whose latest routing note names it, with its lead, specialty and route state. A cancelled task is listed to no worker. A store not read whole is refused. */
export async function tasksOf(store: Store, workerId: string) {
  return (await allTasks(store)).flatMap((t) => {
    const route = latest(t);
    return route?.worker === workerId && !t.canceled ? [{ taskId: t.id, leadId: route.lead, specialty: route.specialty, state: route.state }] : [];
  });
}

/** The most returns one page of a lead's inbox lists. */
export const LIST_PAGE = 100;

/** One page of a lead's returns, LIST_PAGE to a page, after the cursor (a return's file name). nextCursor is the page's last file, or null when no return follows it. */
export function listPage(leadId: string, cursor?: string) {
  const rest = listReturns(leadId).filter((e) => cursor === undefined || e.file > cursor);
  const returns = rest.slice(0, LIST_PAGE);
  return { returns, nextCursor: rest.length > LIST_PAGE ? returns[LIST_PAGE - 1].file : null };
}

export const WAIT_TICK_MS = 500;
export const WAIT_DEFAULT_MS = 30_000;
export const WAIT_MAX_MS = 45_000;
export interface WaitArgs { leadId: string; taskIds?: string[]; timeoutMs?: number }
/** A held return's reason: its first line, after any reply frontmatter. */
const HOLD_LINE = /^(?:---\n[\s\S]*?\n---\n\n)?hold: ([a-z-]+)\n/;
const holdOf = (file: string): string | null => HOLD_LINE.exec(fs.readFileSync(file, "utf8"))?.[1] ?? null;

interface Standing { taskId: string; due: string | null; returned?: { file: string; taskState: string }; hold: string | null }

/** Where each watched task stands in the lead's inbox. A task has a return once a done or failed return was written at or after its latest route (as isRunning counts). A held return is not a return: the hold is the reason of the latest held return. */
function standing(leadId: string, watched: readonly { id: string; routeAt: number; due: string | null }[]): Standing[] {
  const dir = path.join(daemonHome(), "inbox", leadId);
  const files = !fs.existsSync(dir) ? [] : fs.readdirSync(dir).sort().flatMap((file) => {
    const m = RETURN_FILE.exec(file);
    return m ? [{ file, taskId: m[1], taskState: m[2], at: fs.statSync(path.join(dir, file)).mtimeMs }] : [];
  });
  return watched.map(({ id, routeAt, due }) => {
    const mine = files.filter((f) => f.taskId === id && f.at >= routeAt);
    const ret = mine.find((f) => f.taskState !== "held");
    if (ret) return { taskId: id, due, returned: { file: ret.file, taskState: ret.taskState }, hold: null };
    const held = mine.filter((f) => f.taskState === "held").sort((x, y) => x.at - y.at).at(-1);
    return { taskId: id, due, hold: held ? holdOf(path.join(dir, held.file)) : null };
  });
}

/** Whether a due date has passed. A date alone is due at the end of its day (UTC); a date and time, at that instant. No due date is never overdue. */
export function overdueAt(due: string | null, now = Date.now()): boolean {
  if (due === null) return false;
  const at = /^\d{4}-\d{2}-\d{2}$/.test(due) ? Date.parse(due) + 86_400_000 : Date.parse(due);
  return now >= at;
}

/** Waits until every watched task has a return in the lead's inbox, or the timeout passes. The watched tasks are the taskIds (each must be routed to the lead and not cancelled), or else every task routed to the lead that is not cancelled. The store is read once, for the routes; the inbox is re-read every WAIT_TICK_MS. The result lists the returned tasks, the pending ones with their hold reasons and whether each is overdue, and next while some are pending. It keeps no state between calls and takes no write queue. */
export async function waitForReturns(store: Store, a: WaitArgs) {
  const tasks = await allTasks(store);
  const watch = (t: Task) => ({ id: t.id, routeAt: latest(t)?.at ?? 0, due: t.due });
  const watched = a.taskIds === undefined
    ? tasks.filter((t) => ownedBy(t, a.leadId) && !t.canceled).map(watch)
    : [...new Set(a.taskIds)].map((id) => {
        const t = tasks.find((x) => x.id === id);
        if (t === undefined) throw new Error(`no task ${id} in the store`);
        if (!ownedBy(t, a.leadId)) throw new Error(`task ${id} is not routed to lead ${a.leadId}, so no return for it comes to this lead`);
        if (t.canceled) throw new Error(`task ${id} is cancelled, so no return for it comes`);
        return watch(t);
      });
  const deadline = Date.now() + Math.min(a.timeoutMs ?? WAIT_DEFAULT_MS, WAIT_MAX_MS);
  for (;;) {
    const rows = standing(a.leadId, watched);
    const pending = rows.filter((r) => r.returned === undefined);
    if (pending.length === 0 || Date.now() >= deadline) {
      return {
        done: pending.length === 0,
        returned: rows.flatMap((r) => (r.returned ? [{ taskId: r.taskId, ...r.returned }] : [])),
        pending: pending.map((r) => ({ taskId: r.taskId, hold: r.hold, overdue: overdueAt(r.due) })),
        next: pending.length === 0 ? null : "call inbox_wait again",
      };
    }
    await new Promise((resolve) => setTimeout(resolve, Math.min(WAIT_TICK_MS, deadline - Date.now())));
  }
}

// ---------------------------------------------------------------- reading and acknowledging (S-009)

export interface AckArgs { leadId: string; file: string; noteId: string }

/** The text of one return in the lead's inbox, as it was recorded. It changes nothing: the return stays unread. */
export function readReturn(leadId: string, file: string): string {
  const full = path.join(daemonHome(), "inbox", leadId, file);
  if (!fs.existsSync(full)) throw new Error(`no return ${file} in the inbox of lead ${leadId}`);
  return fs.readFileSync(full, "utf8");
}

const processAlive = (pid: number): boolean => {
  try {
    process.kill(pid, 0);
    return true;
  } catch (error) {
    return (error as NodeJS.ErrnoException).code === "EPERM";
  }
};

/** Takes the folder lock of an inbox folder the way the files store takes its own (files/adapter.ts): the pid goes into a temporary
 * file, which is hard-linked to <dir>/.lock, so the lock appears already holding its pid. A lock held by a live process is waited
 * for, up to 30 s; one left by a dead process is cleared. fn is synchronous and runs under the lock. */
async function withFolderLock<T>(dir: string, fn: () => T): Promise<T> {
  const lock = path.join(dir, ".lock");
  const deadline = Date.now() + 30_000;
  for (;;) {
    const tmp = path.join(dir, `.lock.${process.pid}.${crypto.randomUUID()}.tmp`);
    fs.writeFileSync(tmp, String(process.pid), { flag: "wx" });
    try {
      fs.linkSync(tmp, lock);
      break;
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code !== "EEXIST") throw error;
    } finally {
      fs.rmSync(tmp, { force: true });
    }
    let text: string;
    try {
      text = fs.readFileSync(lock, "utf8");
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code === "ENOENT") continue; // released just now: take it again
      throw error;
    }
    const pid = Number(text.trim());
    if (pid && processAlive(pid)) {
      if (Date.now() >= deadline) throw new Error(`timed out after 30 s waiting for the writer (pid ${pid}) of ${dir}`);
      await new Promise((resolve) => setTimeout(resolve, 10));
      continue;
    }
    // The writer is gone: its lock is removed, unless another writer has replaced it.
    try {
      if (fs.readFileSync(lock, "utf8") === text) fs.rmSync(lock, { force: true });
    } catch {
      // already gone
    }
  }
  try {
    return fn();
  } finally {
    fs.rmSync(lock, { force: true });
  }
}

/** Marks one return read. The note must be on the return's task node in the store: the daemon finds it there before the state is
 * written. A return or a note that is not there refuses the ack. The state is rewritten whole, atomically, under the folder lock. */
export async function ackReturn(store: Store, a: AckArgs) {
  const dir = path.join(daemonHome(), "inbox", a.leadId);
  if (!fs.existsSync(path.join(dir, a.file))) throw new Error(`no return ${a.file} in the inbox of lead ${a.leadId}`);
  const taskId = RETURN_FILE.exec(a.file)?.[1];
  if (taskId === undefined) throw new Error(`${a.file} is not a return's file name`);
  const notes = await store.listNotes(taskId);
  if (!notes.complete) throw new Error(`the notes of ${taskId} were not all read, so note ${a.noteId} cannot be checked`);
  if (!notes.notes.some((n) => String(n.id) === a.noteId)) throw new Error(`note ${a.noteId} is not on task ${taskId} in the store, so return ${a.file} is not acknowledged`);
  await withFolderLock(dir, () => {
    const read = readStateOf(dir);
    if (read.has(a.file)) return;
    read.add(a.file);
    const tmp = path.join(dir, `.${crypto.randomBytes(8).toString("hex")}.tmp`);
    fs.writeFileSync(tmp, `${JSON.stringify([...read].sort())}\n`, { mode: 0o600, flag: "wx" });
    fs.renameSync(tmp, path.join(dir, READ_STATE));
  });
  return { file: a.file, state: "read" as const };
}

// ---------------------------------------------------------------- archive and restore (S-008; FR-112)

const inboxFolder = (leadId: string) => path.join(daemonHome(), "inbox", leadId);
const archiveFolder = (leadId: string) => path.join(daemonHome(), "inbox-archive", leadId);

/** Moves a folder under its own lock, the lock the inbox writes take. `check` runs under the lock and throws to refuse; so does a `to`
 * that already exists. The lock file is removed just before the move, so no lock travels into the archive. The check and the move are
 * one synchronous step, so no return can land between them. Nothing is deleted. */
async function moveFolder(from: string, to: string, check: () => void): Promise<void> {
  fs.mkdirSync(path.dirname(to), { recursive: true, mode: 0o700 });
  await withFolderLock(from, () => {
    if (fs.existsSync(to)) throw new Error(`${to} already exists, so ${from} is not moved`);
    check();
    fs.rmSync(path.join(from, ".lock"), { force: true });
    fs.renameSync(from, to);
  });
}

/** Archives a lead's inbox folder to inbox-archive/<leadId>/, with its returns and read state. Refused while any return in it is unread,
 * when the archive folder already exists, or when the lead has no inbox folder. */
export async function archiveInbox(leadId: string) {
  if (!fs.existsSync(inboxFolder(leadId))) throw new Error(`lead ${leadId} has no inbox folder, so there is nothing to archive`);
  await moveFolder(inboxFolder(leadId), archiveFolder(leadId), () => {
    const unread = listReturns(leadId).filter((e) => e.state === "unread");
    if (unread.length > 0) throw new Error(`lead ${leadId} has ${unread.length} unread return(s), so its inbox is not archived; the first is ${unread[0].file}`);
  });
  return { leadId, archived: true };
}

/** Restores an archived inbox folder to inbox/<leadId>/. Refused when the lead has no archive, or when the inbox folder already exists. */
export async function restoreInbox(leadId: string) {
  if (!fs.existsSync(archiveFolder(leadId))) throw new Error(`lead ${leadId} has no archive, so there is nothing to restore`);
  await moveFolder(archiveFolder(leadId), inboxFolder(leadId), () => {});
  return { leadId, restored: true };
}

// ---------------------------------------------------------------- command line

const DEFAULT_PORT = 47964; // the daemon's default port (store-daemon.ts)
const USAGE = "usage: inbox.ts tasks --worker <id> | list --lead <id> [--cursor <file>] | wait --lead <id> [--tasks <id,id>] [--timeout-ms <n>] | read --lead <id> --file <name> --to <path> | ack --lead <id> --file <name> --note <id> | archive --lead <id> | restore --lead <id>; each takes --store-dir <folder> or --project <name>";

/** Calls one of the daemon's tools, with the port and token the MCP shim reads from the daemon's home, and returns the tool's text. */
async function callDaemon(name: string, args: Record<string, unknown>): Promise<string> {
  const home = daemonHome();
  const config = path.join(home, "config.json");
  const port: number = fs.existsSync(config) ? JSON.parse(fs.readFileSync(config, "utf8")).port ?? DEFAULT_PORT : DEFAULT_PORT;
  const token = fs.readFileSync(path.join(home, "token"), "utf8").trim();
  let response: Response;
  try {
    response = await fetch(`http://127.0.0.1:${port}/mcp`, {
      method: "POST",
      headers: { "content-type": "application/json", authorization: `Bearer ${token}` },
      body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/call", params: { name, arguments: args } }),
      signal: AbortSignal.timeout(60_000),
    });
  } catch (error) {
    throw new Error(`the store daemon is not reachable on 127.0.0.1:${port} (home ${home}): ${(error as Error).message}`);
  }
  const reply = (await response.json()) as { error?: { message: string }; result?: { isError?: boolean; content: { text: string }[] } };
  if (reply.error) throw new Error(reply.error.message);
  if (!reply.result) throw new Error("the store daemon sent no result");
  if (reply.result.isError) throw new Error(reply.result.content[0].text);
  return reply.result.content[0].text;
}

/** The flags after the command, as name and value pairs: `--name value`. */
function flagsOf(rest: string[]): Map<string, string> {
  const flags = new Map<string, string>();
  for (let i = 0; i < rest.length; i += 2) {
    if (!rest[i]?.startsWith("--")) throw new Error(`${rest[i]} is not a flag. ${USAGE}`);
    flags.set(rest[i].slice(2), rest[i + 1] ?? "");
  }
  return flags;
}

function need(flags: Map<string, string>, name: string): string {
  const value = flags.get(name);
  if (value === undefined) throw new Error(`--${name} is required. ${USAGE}`);
  return value;
}

/** Each command calls one tool of the daemon, with the declared names it is given. read also names the file its text is saved to (`to`). */
const COMMANDS: Record<string, (f: Map<string, string>) => { tool: string; args: Record<string, unknown>; to?: string }> = {
  tasks: (f) => ({ tool: "inbox_tasks", args: { workerId: need(f, "worker") } }),
  list: (f) => ({ tool: "inbox_list", args: { leadId: need(f, "lead"), cursor: f.get("cursor") } }),
  wait: (f) => ({
    tool: "inbox_wait",
    args: { leadId: need(f, "lead"), taskIds: f.get("tasks")?.split(","), timeoutMs: f.has("timeout-ms") ? Number(f.get("timeout-ms")) : undefined },
  }),
  read: (f) => ({ tool: "inbox_read", args: { leadId: need(f, "lead"), file: need(f, "file") }, to: need(f, "to") }),
  ack: (f) => ({ tool: "inbox_ack", args: { leadId: need(f, "lead"), file: need(f, "file"), noteId: need(f, "note") } }),
  archive: (f) => ({ tool: "inbox_archive", args: { leadId: need(f, "lead") } }),
  restore: (f) => ({ tool: "inbox_restore", args: { leadId: need(f, "lead") } }),
};

async function main(argv: string[]): Promise<void> {
  const command = COMMANDS[argv[0] ?? ""];
  if (!command) throw new Error(USAGE);
  const flags = flagsOf(argv.slice(1));
  const store = flags.has("project") ? { kind: "itsaplan", project: flags.get("project") } : { kind: "files", dir: path.resolve(need(flags, "store-dir")) };
  const { tool, args, to } = command(flags);
  const reply = await callDaemon(tool, { store, ...args });
  if (to === undefined) {
    console.log(reply);
    return;
  }
  // read saves the text as the lead has it, and acknowledges nothing: that is `inbox.ts ack`.
  fs.writeFileSync(to, JSON.parse(reply) as string);
  console.log(`saved the return's text to ${to}`);
}

// import.meta.main, not a path comparison: new URL(import.meta.url).pathname is /C:/... on Windows, so the comparison never held there.
const isMain = import.meta.main;
if (isMain) main(process.argv.slice(2)).catch((error: Error) => { console.error(error.message); process.exit(1); });
