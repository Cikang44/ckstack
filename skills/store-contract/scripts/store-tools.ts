/**
 * The study store's MCP tools, defined once. Each tool has its name, description, access, Valibot input schema and
 * handler. store-mcp.ts serves this table over stdio, and the daemon serves the same table.
 *
 * `access` says what a tool does to the store: "read" tools only read it, and "lead" tools write it. The daemon refuses a
 * call that presents the worker token a "lead" tool, before anything runs (S-010, FR-118). The caller's `access` argument
 * (`callerAccess`) is checked and not used to decide the role. The input schema is the source of the JSON Schema that
 * tools/list returns. Calls are not validated against it here, so an existing call runs as it did before.
 */
import * as v from "valibot";
import { toJsonSchema } from "@valibot/to-json-schema";
import type { Store } from "./study-store.js";
import { StoreError } from "./common.js";
import { HOLD_REASONS, ISO_DATE, TASK_STATES, ackReturn, archiveInbox, cancelTask, listPage, promoteTask, readReturn, recordReturn, restoreInbox, routeTask, setDue, tasksOf, waitForReturns, type AckArgs, type CancelArgs, type DueArgs, type ReturnArgs, type RouteArgs, type WaitArgs } from "./inbox.js";

/** A tool's arguments: untrusted JSON, checked by each handler's use of it. */
export type Args = Record<string, any>;

export type Access = "read" | "lead";
/** The access a call declares (DEC-006): recorded, not verified. */
export type CallerAccess = "lead" | "worker";

export interface StoreTool {
  readonly name: string;
  readonly description: string;
  readonly access: Access;
  readonly input: v.GenericSchema;
  readonly run: (store: Store, args: Args) => unknown;
}

const str = v.string();
const nullishStr = v.nullish(v.string());
const labels = v.optional(v.array(v.string()));
/** The access a call declares, checked before anything runs. Omitted, it is "lead", so an existing call is unchanged (FR-116). */
export const callerAccess = v.optional(v.picklist(["lead", "worker"]), "lead");
const storeArg = v.pipe(
  v.object({
    kind: v.picklist(["files", "itsaplan"]),
    dir: v.optional(v.string()),
    project: v.optional(v.string()),
    base: v.optional(v.string()),
  }),
  v.description("The store this call uses: {kind:'files', dir} or {kind:'itsaplan', project, base}. The daemon holds each project's key; a key file named by a caller is not read."),
);
/** Every tool takes its store first, and may take the caller's access. A call without a store is refused by the server, not here. */
const withStore = (entries: v.ObjectEntries) => v.object({ store: storeArg, access: callerAccess, ...entries });
/** A lead, worker or task name: 1 to 64 letters, digits, - or _. A name reaches a file path only after this check. */
const declaredName = v.pipe(v.string(), v.regex(/^[A-Za-z0-9_-]{1,64}$/, "a name is 1 to 64 letters, digits, - or _"));
/** A specialty is the worker's job: lowercase letters and hyphens. */
const specialtyName = v.pipe(v.string(), v.regex(/^[a-z-]+$/, "a specialty is lowercase letters and hyphens"));
/** A return's file name in the lead's inbox: <taskId>--<state>--<12 hex digits>.md. Checked here, so it reaches a path only as this name. */
const returnFile = v.pipe(v.string(), v.regex(/^[A-Za-z0-9_-]{1,64}--(done|failed|held)--[0-9a-f]{12}\.md$/, "a return's file name is <taskId>--<state>--<12 hex digits>.md"));
/** A due date's form: an ISO date, or a date and time. Whether it is a real date is checked by setDue, as a JSON Schema cannot hold that check. */
const dueDate = v.pipe(v.string(), v.regex(ISO_DATE, "due is an ISO date, such as 2026-12-31 or 2026-12-31T17:00Z"));

export const STORE_TOOLS: readonly StoreTool[] = [
  {
    name: "store_list_nodes",
    description: "List the nodes of the study store. Filter by parent (id or null for roots) and labels (all must match).",
    access: "read",
    input: withStore({ parent: nullishStr, labels }),
    run: (s, a) => s.listNodes({ parent: a.parent, labels: a.labels }),
  },
  {
    name: "store_read_node",
    description: "Read one node: its title, parent and body.",
    access: "read",
    input: withStore({ id: str }),
    run: (s, a) => s.readNode(a.id),
  },
  {
    name: "store_list_notes",
    description: "List every note on a node, in order, with replyTo and createdAt. Check `complete`.",
    access: "read",
    input: withStore({ nodeId: str }),
    run: (s, a) => s.listNotes(a.nodeId),
  },
  {
    name: "store_append_note",
    description: "Append a note to a node. Notes are append-only; a correction is a new note with replyTo set.",
    access: "lead",
    input: withStore({ nodeId: str, body: str, replyTo: nullishStr }),
    run: (s, a) => s.appendNote(a.nodeId, a.body, { replyTo: a.replyTo ?? null }),
  },
  {
    name: "store_list_documents",
    description: "List the documents, optionally filtered by parent.",
    access: "read",
    input: withStore({ parent: nullishStr, labels }),
    run: (s, a) => s.listDocuments({ parent: a.parent, labels: a.labels }),
  },
  {
    name: "store_read_document",
    description: "Read one document: its text and version.",
    access: "read",
    input: withStore({ id: str }),
    run: (s, a) => s.readDocument(a.id),
  },
  {
    name: "store_write_document",
    description: "Write a document. `version` must be the version you read; a stale version is refused.",
    access: "lead",
    input: withStore({ id: str, text: str, version: v.number() }),
    run: (s, a) => s.writeDocument(a.id, a.text, a.version),
  },
  {
    name: "store_create_node",
    description: "Lead only. Create a child item under a node, with a title and a body, in the project's completed column. Returns the new item's id as its key. Needs an itsaplan store: a files store refuses it.",
    access: "lead",
    input: withStore({ parent: str, title: str, body: str }),
    run: (s, a) => {
      if (!("createChildNode" in s)) throw new StoreError("store_create_node needs an itsaplan store: a files store has no child items to create");
      return s.createChildNode(a.parent, { title: a.title, body: a.body });
    },
  },
  {
    name: "store_link_nodes",
    description: "Lead only. Link two items with a relates link. If a relates link between them already exists, in either direction, nothing is created. Returns the link's id and whether this call created it. Needs an itsaplan store: a files store refuses it.",
    access: "lead",
    input: withStore({ source: str, target: str }),
    run: (s, a) => {
      if (!("linkNodes" in s)) throw new StoreError("store_link_nodes needs an itsaplan store: a files store has no links between items");
      return s.linkNodes(a.source, a.target);
    },
  },
  {
    name: "store_search_nodes",
    description: "Search nodes: every word must occur (case-insensitive substring); with no full match, items with some words are returned with partial true.",
    access: "read",
    input: withStore({ text: str }),
    run: (s, a) => s.searchNodes(a.text),
  },
  {
    name: "store_search_notes",
    description: "Search note bodies: every word must occur in one note. Optionally within one node.",
    access: "read",
    input: withStore({ text: str, nodeId: nullishStr }),
    run: (s, a) => s.searchNotes(a.text, { nodeId: a.nodeId }),
  },
  {
    name: "store_search_documents",
    description: "Search documents: the whole query as one phrase, case-insensitive.",
    access: "read",
    input: withStore({ text: str }),
    run: (s, a) => s.searchDocuments(a.text),
  },
  {
    name: "inbox_route",
    description: "Lead only. Route a task to a named worker under a specialty: appends the routing note to the task's node, with state running, or queued when the lead already runs its leadTaskLimit tasks. The first route sets the owning lead. A route by another lead, or to a missing or Canceled task, is refused. Returns started and queued.",
    access: "lead",
    input: withStore({ taskId: declaredName, leadId: declaredName, workerId: declaredName, specialty: specialtyName }),
    run: (s, a) => routeTask(s, a as RouteArgs),
  },
  {
    name: "inbox_promote",
    description: "Lead only. Start the oldest queued task of the lead when a slot is free: appends its routing note with state running, and returns its taskId, or null when no slot is free or nothing is queued.",
    access: "lead",
    input: withStore({ leadId: declaredName }),
    run: (s, a) => promoteTask(s, a.leadId),
  },
  {
    name: "inbox_return",
    description: "Record a worker's return for a task routed to the caller, in the owning lead's inbox. taskState is done, failed or held; a held return needs a reason (usage-limit, sign-in, server-busy or agent-restarting). A queued task's return is refused until it is promoted.",
    access: "read",
    input: withStore({ workerId: declaredName, taskId: declaredName, taskState: v.picklist(TASK_STATES), text: str, reason: v.optional(v.picklist(HOLD_REASONS)) }),
    run: (s, a) => recordReturn(s, a as ReturnArgs),
  },
  {
    name: "inbox_tasks",
    description: "A worker lists the tasks routed to it: each task node whose latest routing note names the caller's workerId, with its taskId, leadId, specialty and state (running or queued). A store that is not read whole is an error, not an empty list.",
    access: "read",
    input: withStore({ workerId: declaredName }),
    run: (s, a) => tasksOf(s, a.workerId),
  },
  {
    name: "inbox_list",
    description: "Lead only. The caller's own leadId inbox: its returns, 100 to a page, each with taskId, taskState, file, replyTo (the first return a reply corrects, or null) and state (unread or read). Pass nextCursor back as cursor for the next page.",
    access: "lead",
    input: withStore({ leadId: declaredName, cursor: v.optional(v.string()) }),
    run: (_s, a) => listPage(a.leadId, a.cursor),
  },
  {
    name: "inbox_wait",
    description: "The lead waits for returns: taskIds (default every task routed to leadId that is not cancelled) and timeoutMs (default 30000, capped at 45000) bound the wait. It re-reads the lead's inbox every 500 ms until each task has a done or failed return. A held return does not count: the task stays pending, with its latest hold reason. A pending task carries overdue: true once its due date has passed. On timeout it returns the pending tasks and next: 'call inbox_wait again'. It keeps no state and does not take the write queue.",
    access: "read",
    input: withStore({ leadId: declaredName, taskIds: v.optional(v.array(declaredName)), timeoutMs: v.optional(v.pipe(v.number(), v.integer(), v.minValue(0)), 30000) }),
    run: (s, a) => waitForReturns(s, a as WaitArgs),
  },
  {
    name: "inbox_read",
    description: "Lead only. The text of one return in the caller's own leadId inbox, by its file name, as it was recorded. It changes nothing: the return stays unread until inbox_ack.",
    access: "lead",
    input: withStore({ leadId: declaredName, file: returnFile }),
    run: (_s, a) => readReturn(a.leadId, a.file),
  },
  {
    name: "inbox_ack",
    description: "Lead only. Marks one return in the caller's own leadId inbox as read. noteId is the store note that recorded the return: it must be on the return's task node, or the ack is refused and the return stays unread. A read return stays read across restarts.",
    access: "lead",
    input: withStore({ leadId: declaredName, file: returnFile, noteId: v.pipe(v.string(), v.minLength(1)) }),
    run: (s, a) => ackReturn(s, a as AckArgs),
  },
  {
    name: "inbox_archive",
    description: "Lead only. Moves the caller's own leadId inbox folder to inbox-archive/<leadId>/, with its returns and read state. Refused while any return in it is unread, and when the archive folder already exists. Nothing is deleted.",
    access: "lead",
    input: withStore({ leadId: declaredName }),
    run: (_s, a) => archiveInbox(a.leadId),
  },
  {
    name: "inbox_restore",
    description: "Lead only. Moves the caller's own leadId archive back to its inbox folder, so its returns can be read again. Refused when the inbox folder already exists. Nothing is deleted.",
    access: "lead",
    input: withStore({ leadId: declaredName }),
    run: (_s, a) => restoreInbox(a.leadId),
  },
  {
    name: "inbox_cancel",
    description: "Lead only. Cancels a task the caller's leadId owns: appends the note 'cancelled by=<leadId>' to the task's node. A cancelled task is listed to no worker and not by the default inbox_wait; a return for it and a route to it are refused, with a message that says it is cancelled; and its slot is freed. A lead other than the owner, or a task with no route, is refused.",
    access: "lead",
    input: withStore({ taskId: declaredName, leadId: declaredName }),
    run: (s, a) => cancelTask(s, a as CancelArgs),
  },
  {
    name: "inbox_set_due",
    description: "Lead only. Sets the due date of a task the caller's leadId owns: appends the note 'due=<date>' to the task's node. due is an ISO date (2026-12-31) or a date and time. Once it has passed, inbox_wait marks the task's pending entry overdue: true. A lead other than the owner, or a task with no route, is refused.",
    access: "lead",
    input: withStore({ taskId: declaredName, leadId: declaredName, due: dueDate }),
    run: (s, a) => setDue(s, a as DueArgs),
  },
];

/**
 * The itsaplan tools the daemon forwards, by access (S-010). The repo names these two writes, so both are lead-only. A call
 * that presents the worker token may name a forwarded tool only if this table marks it "read", and none is marked so: a
 * worker is refused every forwarded tool, including a write this table does not name.
 */
export const ITSAPLAN_ACCESS: ReadonlyMap<string, Access> = new Map<string, Access>([["add_comment", "lead"], ["update_document", "lead"]]);

/** The refusal of a worker's call to a lead tool or to a forwarded tool. It names inbox_return, where a worker's result goes. */
export const workerRefusal = (tool: string): string =>
  `refused: ${tool} is lead-only, and the worker token cannot run it; return the result through inbox_return`;

/** The JSON Schema of a tool's input. The draft marker is left out, as tools/list never carried one. */
function inputJsonSchema(input: v.GenericSchema): Record<string, unknown> {
  const { $schema: _draft, ...schema } = toJsonSchema(input, { errorMode: "throw" });
  return schema;
}

/** The entries tools/list returns: name, description and the JSON Schema of the input. Access is not listed. */
export const storeToolList = STORE_TOOLS.map(({ name, description, input }) => ({
  name,
  description,
  inputSchema: inputJsonSchema(input),
}));

const byName = new Map(STORE_TOOLS.map((tool) => [tool.name, tool]));

/** The tool a call names. An unknown name is an error. */
export function storeTool(name: string): StoreTool {
  const tool = byName.get(name);
  if (!tool) throw new Error(`unknown tool ${name}`);
  return tool;
}
