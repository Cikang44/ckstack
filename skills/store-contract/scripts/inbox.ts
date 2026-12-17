/**
 * Routing and returns (S-007; FR-111, FR-114). `routeTask` appends a routing note to a task's store node. `recordReturn`
 * writes a worker's return into the lead's inbox folder under the daemon home. Both run in the daemon, after the Valibot
 * checks of their arguments in store-tools.ts, so every name reaches a path only once it has been checked.
 *
 * A task is a store node, and its id is the taskId; a [Tn.m] tag is for people. A route is the note
 * `routed: worker=<workerId> lead=<leadId> specialty=<name>`. The first route sets the owning lead; the current worker
 * is the worker of the latest route. A return is the file `<taskId>--<taskState>--<first 12 hex of SHA-256 of the text>.md`
 * in `<home>/inbox/<leadId>/`. It is written to a temporary file and hard-linked into place, so it is whole or absent,
 * and a second file with the same name is a repeat, not a second record. A held return's file opens with `hold: <reason>`
 * and a blank line; the hash is of the text alone.
 */
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import type { Store } from "./study-store.js";

export const TASK_STATES = ["done", "failed", "held"] as const;
export const HOLD_REASONS = ["usage-limit", "sign-in", "server-busy", "agent-restarting"] as const;

/** The daemon's home: CKSTACK_DAEMON_HOME, or ~/.ckstack/store-daemon. */
export function daemonHome(): string {
  return process.env.CKSTACK_DAEMON_HOME ?? path.join(os.homedir(), ".ckstack", "store-daemon");
}

interface Route { worker: string; lead: string; specialty: string }
const ROUTE = /^routed: worker=([A-Za-z0-9_-]{1,64}) lead=([A-Za-z0-9_-]{1,64}) specialty=([a-z-]+)$/m;

/** The task's state and its routes, in order. A store that is not read whole is refused: a route it missed could change the owner. */
async function taskAndRoutes(store: Store, taskId: string): Promise<{ state: string | null; routes: Route[] }> {
  const nodes = await store.listNodes();
  if (!nodes.complete) throw new Error("the store's nodes were not all read, so the task cannot be checked");
  const node = nodes.nodes.find((n) => n.id === taskId);
  if (!node) throw new Error(`no task ${taskId} in the store`);
  const notes = await store.listNotes(taskId);
  if (!notes.complete) throw new Error(`the notes of ${taskId} were not all read, so its routes cannot be checked`);
  const routes = notes.notes.flatMap((n) => {
    const m = ROUTE.exec(n.body);
    return m ? [{ worker: m[1], lead: m[2], specialty: m[3] }] : [];
  });
  return { state: node.state ?? null, routes };
}

export interface RouteArgs { taskId: string; leadId: string; workerId: string; specialty: string }
export interface ReturnArgs { workerId: string; taskId: string; taskState: (typeof TASK_STATES)[number]; text: string; reason?: (typeof HOLD_REASONS)[number] }

/** Routes a task to a worker under a lead. Refused: a missing or Canceled task, and a lead other than the task's owner. */
export async function routeTask(store: Store, a: RouteArgs) {
  const { state, routes } = await taskAndRoutes(store, a.taskId);
  if (state === "canceled") throw new Error(`task ${a.taskId} is Canceled, so it cannot be routed`);
  const owner = routes[0]?.lead;
  if (owner !== undefined && owner !== a.leadId) throw new Error(`task ${a.taskId} belongs to lead ${owner}, so lead ${a.leadId} cannot route it`);
  await store.appendNote(a.taskId, `routed: worker=${a.workerId} lead=${a.leadId} specialty=${a.specialty}`);
  return { taskId: a.taskId, leadId: a.leadId, workerId: a.workerId, specialty: a.specialty };
}

/** Records a return for a task whose current worker is the caller. A held return needs a reason; a done or failed one takes none. */
export async function recordReturn(store: Store, a: ReturnArgs) {
  if (a.taskState === "held" && a.reason === undefined) throw new Error("a held return needs a reason");
  if (a.taskState !== "held" && a.reason !== undefined) throw new Error("only a held return takes a reason");
  const { routes } = await taskAndRoutes(store, a.taskId);
  const current = routes.at(-1);
  if (current === undefined || current.worker !== a.workerId) throw new Error(`task ${a.taskId} is not routed to worker ${a.workerId}, so its return is refused`);
  const lead = routes[0].lead;
  const hash = crypto.createHash("sha256").update(a.text).digest("hex").slice(0, 12);
  const name = `${a.taskId}--${a.taskState}--${hash}.md`;
  const dir = path.join(daemonHome(), "inbox", lead);
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
  const tmp = path.join(dir, `.${crypto.randomBytes(8).toString("hex")}.tmp`);
  fs.writeFileSync(tmp, a.reason === undefined ? a.text : `hold: ${a.reason}\n\n${a.text}`, { mode: 0o600, flag: "wx" });
  try {
    fs.linkSync(tmp, path.join(dir, name)); // fails if the name exists, so a record is never replaced
    return { leadId: lead, file: name, repeat: false };
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code !== "EEXIST") throw error;
    return { leadId: lead, file: name, repeat: true };
  } finally {
    fs.rmSync(tmp, { force: true });
  }
}
