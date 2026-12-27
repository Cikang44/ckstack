import { StoreError, asList, idOf, type ListBody } from "../scripts/common.js";
import type { operations } from "./client.generated";

// ---------------------------------------------------------------- itsaplan

type Id = string | number;

/** A 200 response body the generated client declares for one operation. */
type Ok<Op extends keyof operations> = operations[Op]["responses"][200]["content"]["application/json"];

// REST operations the generated client covers (openapi.config.json): typed from client.generated.ts.
type IssueRow = Ok<"getIssuesByIssueId">;
type FeedPage = Ok<"getIssuesByIssueIdFeed">;
type FeedCursor = NonNullable<FeedPage["nextCursor"]>;
type DocumentSummary = Ok<"getProjectsByProjectKeyDocuments">[number];
type DocumentRow = Ok<"getProjectsByProjectKeyDocumentsByDocumentId">;

/**
 * A feed row as the adapter reads it. The generated item type does not declare `comment_html`, which the adapter
 * falls back to when `body` is absent. It stays local here; the client is not changed (see the T-016 report).
 */
type FeedRow = FeedPage["items"][number] & { comment_html?: string | null };

/**
 * The documents list. The contract types the response as a bare array; the adapter also accepts an object with a
 * `nextCursor`, so that branch is kept here (see the T-016 report).
 */
type DocumentList = DocumentSummary[] | { items?: DocumentSummary[]; results?: DocumentSummary[]; nextCursor?: unknown };

// MCP tools the generated client does not cover: local types for the parts of each reply the adapter reads.
type McpId = number | string;
type McpIssue = {
  id: McpId;
  identifier?: string | null;
  title?: string | null;
  description?: string | null;
  parentId?: McpId | null;
  labelIds?: McpId[];
  columnId?: McpId | null;
  initiativeId?: McpId | null;
  createdAt?: string | null;
  /** The issue's links in both directions, as get_issue lists them (FR-128). An entry's `issue` is the other issue. */
  links?: McpLink[];
};
type McpLink = { id: McpId; kind?: string | null; direction?: string | null; issue?: { id: McpId; identifier?: string | null } | null };
type McpList<T> = T[] | { issues?: T[]; items?: T[]; results?: T[]; documents?: T[] };
type McpProject = {
  id?: McpId;
  labels?: { id: McpId; name: string }[];
  columns?: { id: McpId; stateType?: string | null }[];
};
type McpDocumentRef = { id: McpId; title?: string | null };
type McpActivityItem = { id: McpId; body?: string | null; replyToId?: McpId | null; replies?: McpActivityItem[] };
type McpActivity = { items?: McpActivityItem[]; nextCursor?: string | null };
type McpEnvelope = { result?: { content?: { text?: string }[]; isError?: boolean }; error?: unknown };

/** The shape of a node the store contract returns (store-contract section 2). */
type ItsaplanNode = {
  id: string;
  identifier: string | null;
  title: string;
  parent: string | null;
  labels: string[];
  state: string | null;
  initiative: string | null;
};

/** A note's body starts with its request key, as `[request:<key>]` on a line of its own (FR-110). Reads take it off. */
const REQUEST_TAG = /^\[request:[A-Za-z0-9-]+\]\n?/;
/** A write is tried this many times in all; before each retry, the node is searched for the write's request key. */
const WRITE_ATTEMPTS = 3;

type LabelMaps = {
  byName: Map<string, string>;
  byId: Map<string, string>;
  stateOf: Map<string, string | null>;
  /** The id of the project's column whose stateType is completed, or null if it has none (FR-127). */
  completedColumn: string | null;
  /** The project's id, which the move operation needs. */
  projectId: string | null;
  /** The column for each contract state (backlog, todo, in-progress, done, canceled). */
  columnOfState: Map<string, string>;
};

/**
 * The itsaplan adapter. It is the reference for the contract's semantics: the files adapter is checked
 * against it. Searches use the server's own search, and the adapter checks each hit's text, so `partial` is decided
 * by the same rule the files adapter uses.
 */
/** An id that goes into an upstream URL path: letters, digits, dashes and underscores, at most 64 characters. Anything else,
 * such as a slash, a dot or a percent sign, is refused before a request is made, so it cannot reach another path on the
 * origin with the project key attached. The message does not echo the value. */
const PATH_ID = /^[A-Za-z0-9_-]{1,64}$/;
export function pathId(value: unknown, what: string): string {
  const text = String(value);
  if (!PATH_ID.test(text)) {
    throw new StoreError(`${what} is not an itsaplan id: it must be letters, digits, dashes or underscores, at most 64 characters`);
  }
  return text;
}

export function itsaplanStore({
  base,
  scope,
  key,
  fetchImpl = fetch,
}: {
  base?: string;
  scope?: string;
  key?: string;
  fetchImpl?: typeof fetch;
}) {
  if (!scope) throw new StoreError("the itsaplan store needs a scope: the project key");
  if (!key) throw new StoreError("the itsaplan store needs an API key");
  // Narrowed once here: the closures below use the project key as a string.
  const projectKey: string = scope;
  if (!base) throw new StoreError("the itsaplan store needs a base: the origin, for example https://<your-itsaplan-host>");
  // Accept the origin with or without the /api suffix; the routes below are added under /api.
  const origin = base.replace(/\/+$/, "").replace(/\/api$/, "");

  // A tracker that echoes the key back must not get it into an error (FR-151).
  const redact = (text: string): string => text.split(key).join("[key]");

  // REST, covered by the generated client: the response is typed by the caller's `T`.
  const rest = async <T>(route: string, attempt = 0): Promise<T> => {
    const response = await fetchImpl(`${origin}/api${route}`, { headers: { "x-api-key": key } });
    if (!response.ok) {
      const body = await response.text();
      // Rate limited by key: wait as the server says, then retry.
      const wait = /Try again in (\d+)\s*s/.exec(body);
      if (response.status === 429 && wait && attempt < 8) {
        await new Promise((resolve) => setTimeout(resolve, (Number(wait[1]) + 1) * 1000));
        return rest<T>(route, attempt + 1);
      }
      throw new StoreError(`GET ${route} -> ${response.status} ${redact(body)}`);
    }
    return (await response.json()) as T;
  };

  // REST writes: the move operation is the only one so far. Its id is checked by pathId before the call, and the body is JSON.
  const restWrite = async (method: "POST", route: string, body: object): Promise<void> => {
    const response = await fetchImpl(`${origin}/api${route}`, {
      method,
      headers: { "x-api-key": key, "Content-Type": "application/json" },
      body: JSON.stringify(body),
    });
    if (!response.ok) {
      const text = await response.text();
      throw new StoreError(`${method} ${route} -> ${response.status} ${redact(text).slice(0, 200)}`);
    }
  };

  // MCP tools, not covered by the generated client: the caller's `T` is a local type (see above).
  let rpcId = 1;
  const pause = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));
  const mcp = async <T = unknown>(name: string, args: object, attempt = 0): Promise<T> => {
    const response = await fetchImpl(`${origin}/api/mcp`, {
      method: "POST",
      headers: {
        "x-api-key": key,
        "Content-Type": "application/json",
        Accept: "application/json, text/event-stream",
      },
      body: JSON.stringify({ jsonrpc: "2.0", id: rpcId++, method: "tools/call", params: { name, arguments: args } }),
    });
    const raw = await response.text();
    const line = raw
      .split("\n")
      .map((l) => l.replace(/^data: /, ""))
      .filter((l) => l.startsWith("{"))
      .pop();
    if (!line) throw new StoreError(`${name}: no JSON in response (${response.status})`);
    const envelope = JSON.parse(line) as McpEnvelope;
    const result = envelope.result;
    const text = (result?.content ?? []).map((c) => c.text ?? "").join("\n");
    const failure = envelope.error ? JSON.stringify(envelope.error) : result?.isError ? text : null;
    if (failure) {
      // The server rate-limits by key and says how long to wait. Wait, then retry; give up after a few tries.
      const wait = /Try again in (\d+)\s*s/.exec(failure);
      if (wait && attempt < 8) {
        await pause((Number(wait[1]) + 1) * 1000);
        return mcp<T>(name, args, attempt + 1);
      }
      throw new StoreError(`${name}: ${redact(failure).slice(0, 300)}`);
    }
    try {
      return JSON.parse(text) as T;
    } catch {
      return { raw: text } as T;
    }
  };

  // Labels are names in the contract and ids in itsaplan. The project's label list is read once per store.
  let labelMaps: LabelMaps | null = null;
  const labelsOf = async (): Promise<LabelMaps> => {
    if (!labelMaps) {
      const project = await mcp<McpProject>("get_project", { projectKey });
      const list = project.labels ?? [];
      // A column's state type, in the contract's vocabulary (store-contract section 6). Column names differ per project.
      const STATE: Record<string, string> = {
        backlog: "backlog",
        unstarted: "todo",
        started: "in-progress",
        completed: "done",
        canceled: "canceled",
      };
      const completed = (project.columns ?? []).find((c) => c.stateType === "completed");
      const columnOfState = new Map<string, string>();
      for (const c of project.columns ?? []) {
        const state = STATE[c.stateType ?? ""];
        if (state && !columnOfState.has(state)) columnOfState.set(state, String(c.id));
      }
      labelMaps = {
        byName: new Map(list.map((l): [string, string] => [l.name, String(l.id)])),
        byId: new Map(list.map((l): [string, string] => [String(l.id), l.name])),
        stateOf: new Map((project.columns ?? []).map((c): [string, string | null] => [String(c.id), STATE[c.stateType ?? ""] ?? null])),
        completedColumn: completed ? String(completed.id) : null,
        projectId: project.id !== undefined ? String(project.id) : null,
        columnOfState,
      };
    }
    return labelMaps;
  };

  const toNode = (row: McpIssue, labels: LabelMaps): ItsaplanNode => ({
    id: String(row.id),
    identifier: row.identifier ?? null,
    title: row.title ?? "",
    parent: idOf(row.parentId),
    labels: (row.labelIds ?? [])
      .map((id) => labels.byId.get(String(id)))
      .filter((name): name is string => Boolean(name))
      .sort(),
    state: labels.stateOf.get(String(row.columnId)) ?? null,
    initiative: row.initiativeId === null || row.initiativeId === undefined ? null : String(row.initiativeId),
  });

  /** The most issues one list_issues call returns. */
  const LIMIT = 500;
  /** The pages one listing reads before it stops and reports `complete: false`. */
  const MAX_PAGES = 200;
  /**
   * Every issue that matches the filter. list_issues returns at most LIMIT rows and has no cursor, so the listing is
   * read in pages sorted by creation, newest first. Each page after the first asks for the issues created before the
   * oldest one read so far. createdTo is exclusive, so the bound is one millisecond past that instant, which keeps any
   * other issue created in the same millisecond. A page that is not full is the last. `complete` is false only when a
   * page cannot move the bound (every issue in it shares one millisecond) or the page cap is reached.
   */
  async function listIssueRows(filter: { labels?: string[]; includeArchived?: boolean; parent?: Id | null }) {
    const labels = await labelsOf();
    const labelIds: string[] = [];
    for (const name of filter.labels ?? []) {
      const id = labels.byName.get(name);
      if (!id) return null; // a label the project does not have matches nothing
      labelIds.push(id);
    }
    const args: {
      projectKey: string;
      limit: number;
      view: "full";
      sort: "created";
      dir: "desc";
      includeArchived?: "true";
      parentId?: number;
      labelIds?: string;
      createdTo?: string;
    } = { projectKey, limit: LIMIT, view: "full", sort: "created", dir: "desc" };
    if (filter.includeArchived) args.includeArchived = "true";
    if (filter.parent !== undefined && filter.parent !== null) args.parentId = Number(filter.parent);
    if (labelIds.length) args.labelIds = labelIds.join(",");
    const read: McpIssue[] = [];
    const seen = new Set<string>();
    let complete = false;
    for (let page = 0; page < MAX_PAGES; page += 1) {
      const batch = asList<McpIssue>(await mcp<ListBody<McpIssue>>("list_issues", args));
      for (const row of batch) {
        const key = String(row.id);
        if (seen.has(key)) continue;
        seen.add(key);
        read.push(row);
      }
      if (batch.length < LIMIT) {
        complete = true;
        break;
      }
      const oldest = Math.min(...batch.map((row) => Date.parse(row.createdAt ?? "")));
      if (!Number.isFinite(oldest)) break;
      const bound = new Date(oldest + 1).toISOString();
      // ISO timestamps in one format compare as strings. A bound that does not move back is a stall.
      if (args.createdTo !== undefined && bound >= args.createdTo) break;
      args.createdTo = bound;
    }
    const rows = filter.parent !== undefined ? read.filter((r) => idOf(r.parentId) === idOf(filter.parent)) : read;
    return { rows, labels, complete };
  }

  /** The feed's path for one page: `limit`, then `cursor` (the previous page's nextCursor, as JSON), when there is one. */
  const feedPath = (nodeId: Id, cursor: FeedCursor | null): string => {
    const query: NonNullable<operations["getIssuesByIssueIdFeed"]["parameters"]["query"]> = cursor
      ? { limit: 500, cursor: JSON.stringify(cursor) }
      : { limit: 500 };
    const qs = Object.entries(query)
      .map(([name, value]) => `${name}=${encodeURIComponent(String(value))}`)
      .join("&");
    return `/issues/${pathId(nodeId, "the node")}/feed?${qs}`;
  };

  /** Every row of a node's feed, paged. `complete` is false if the cursor stops before the last page. */
  async function feedRows(nodeId: Id): Promise<{ rows: FeedRow[]; complete: boolean }> {
    const seen = new Set<string>();
    const rows: FeedRow[] = [];
    let cursor: FeedCursor | null = null;
    for (let page = 0; page < 40; page += 1) {
      const body: FeedPage = await rest<FeedPage>(feedPath(nodeId, cursor));
      const batch = asList<FeedRow>(body);
      let fresh = 0;
      for (const row of batch) {
        const rowKey = String(row.id);
        if (seen.has(rowKey)) continue;
        seen.add(rowKey);
        fresh += 1;
        rows.push(row);
      }
      const next: FeedCursor | null = Array.isArray(body) ? null : (body.nextCursor ?? null);
      if (!next) return { rows, complete: true };
      if (batch.length === 0 || fresh === 0 || JSON.stringify(next) === JSON.stringify(cursor)) break;
      cursor = next;
    }
    return { rows, complete: false };
  }

  /** Every note on a node, through the feed (the same reader as listNotes). Paged; `complete` is false if the cursor stops. */
  async function feedNotes(nodeId: Id) {
    const { rows, complete } = await feedRows(nodeId);
    const notes = rows
      .filter((row) => (row.kind ?? "comment") === "comment")
      .map((row) => ({
        id: String(row.id),
        body: String(row.body ?? row.comment_html ?? "").replace(REQUEST_TAG, ""),
        replyTo: idOf(row.replyToId),
        createdAt: row.createdAt ?? null,
      }));
    return { notes, complete };
  }

  /** The note on a node that carries a request key, if there is one. If the feed did not read in full, absence proves nothing, so it throws. */
  async function findRequest(nodeId: Id, key: string): Promise<{ id: string } | null> {
    const { rows, complete } = await feedRows(nodeId);
    const tag = `[request:${key}]`;
    const hit = rows.find((row) => (row.kind ?? "comment") === "comment" && String(row.body ?? row.comment_html ?? "").startsWith(tag));
    if (hit) return { id: String(hit.id) };
    if (!complete) throw new StoreError(`request ${key} not found on ${nodeId}, and the node's notes did not read in full`);
    return null;
  }

  /** Every comment on an issue, replies included, following the cursor. */
  async function allComments(issueId: Id) {
    const out: { id: string; body: string; replyTo: string | null }[] = [];
    const seen = new Set<string>();
    let cursor: string | null | undefined;
    for (let page = 0; page < 200; page += 1) {
      const before = out.length;
      const r: McpActivity = await mcp<McpActivity>("list_issue_activity", {
        issueId: Number(issueId),
        filter: "comments",
        limit: 100,
        ...(cursor ? { cursor } : {}),
      });
      const add = (row: McpActivityItem, replyTo: string | null) => {
        const id = String(row.id);
        if (seen.has(id)) return;
        seen.add(id);
        out.push({ id, body: row.body ?? "", replyTo });
      };
      for (const it of r.items ?? []) {
        add(it, it.replyToId == null ? null : String(it.replyToId));
        for (const rep of it.replies ?? []) add(rep, String(it.id));
      }
      if (!r.nextCursor) return { notes: out, complete: true };
      // The server's cursor can stop advancing; the rest of the comments cannot be read, so the read is incomplete.
      if (out.length === before) return { notes: out, complete: false };
      cursor = r.nextCursor;
    }
    return { notes: out, complete: false };
  }

  /** An item's searchable text, as the files adapter builds it. */
  async function textOf(kind: "node" | "document", id: Id): Promise<{ text: string; complete: boolean }> {
    if (kind === "node") {
      const issue = await mcp<McpIssue>("get_issue", { issueId: Number(id) });
      const comments = await feedNotes(id);
      const text = [issue.identifier ?? "", issue.title ?? "", issue.description ?? "", ...comments.notes.map((c) => c.body)].join("\n");
      return { text, complete: comments.complete };
    }
    const doc = await rest<DocumentRow>(`/projects/${projectKey}/documents/${pathId(id, "the document")}`);
    return { text: `${doc.title ?? ""}\n${doc.content ?? ""}`, complete: true };
  }

  const wordsOf = (text: string | null | undefined): string[] => String(text ?? "").trim().split(/\s+/).filter(Boolean);
  const hasAll = (text: string, ws: string[]): boolean => ws.every((w) => text.toLowerCase().includes(w.toLowerCase()));

  const rowsOf = <T>(r: McpList<T>): T[] => (Array.isArray(r) ? r : (r.issues ?? r.items ?? r.results ?? r.documents ?? []));

  /** Runs fn over items, at most n at a time. Keeps the order of the results. */
  async function mapLimit<T, R>(items: T[], n: number, fn: (item: T) => Promise<R>): Promise<R[]> {
    const out = new Array<R>(items.length);
    let i = 0;
    await Promise.all(
      Array.from({ length: Math.min(n, items.length) }, async () => {
        while (i < items.length) {
          const k = i;
          i += 1;
          out[k] = await fn(items[k]);
        }
      }),
    );
    return out;
  }

  /**
   * The contract's rule, applied to the candidates the server returns. The server's search is a superset:
   * it also returns some items for text that is in their subtasks or labels (probed in the parity test), so the
   * rule is applied to each item's own text here. If some items hold every word, those are the result with
   * `partial: false`. If none does, the items that hold some word are returned with `partial: true`.
   * `complete` is false when an item's text could not be read in full.
   */
  async function searchItems(kind: "node" | "document", text: string, candidates: string[]) {
    const ws = wordsOf(text);
    if (ws.length === 0) return { ids: [] as string[], partial: false, complete: true };
    const reads = await mapLimit(candidates, 4, async (id) => ({ id, ...(await textOf(kind, id)) }));
    const complete = reads.every((r) => r.complete);
    const all = reads.filter((r) => hasAll(r.text, ws)).map((r) => r.id);
    if (all.length > 0) return { ids: all.sort(), partial: false, complete };
    const some = reads.filter((r) => ws.some((w) => r.text.toLowerCase().includes(w.toLowerCase()))).map((r) => r.id);
    return { ids: some.sort(), partial: true, complete };
  }

  /** The relates link between an item and another, in either direction, as get_issue shows the item's links; null when there is none (FR-128). */
  const relatesLinkOf = async (source: Id, target: Id): Promise<{ id: string } | null> => {
    const issue = await mcp<McpIssue | null>("get_issue", { issueId: Number(source) });
    const link = (issue?.links ?? []).find((l) => l.kind === "relates" && idOf(l.issue?.id) === idOf(target));
    return link ? { id: String(link.id) } : null;
  };

  return {
    kind: "itsaplan",
    describe: () => `itsaplan project ${projectKey}`,

    async listNodes(filter: { labels?: string[]; includeArchived?: boolean; parent?: Id | null } = {}) {
      const r = await listIssueRows(filter);
      if (r === null) return { nodes: [] as ItsaplanNode[], complete: true };
      return { nodes: r.rows.map((row) => toNode(row, r.labels)), complete: r.complete };
    },

    /** Moves a node to the column of a contract state. The store's state is its column, so this is how a state is written. */
    async setState(id: Id, state: string): Promise<void> {
      const labels = await labelsOf();
      const columnId = labels.columnOfState.get(state);
      if (!columnId) throw new StoreError(`project ${projectKey} has no column for the state ${state}`);
      if (!labels.projectId) throw new StoreError(`project ${projectKey} has no id, so a node cannot be moved`);
      await restWrite("POST", `/issues/${pathId(id, "the node")}/move`, { columnId: Number(columnId), projectId: Number(labels.projectId) });
    },

    async readNode(id: Id) {
      const row = await rest<IssueRow>(`/issues/${pathId(id, "the node")}`);
      return { id: idOf(row.id), title: row.title ?? "", parent: idOf(row.parentId), body: String(row.description ?? "") };
    },

    /** Notes on a node: the feed, paged (see feedNotes). */
    async listNotes(nodeId: Id) {
      return feedNotes(nodeId);
    },

    /**
     * Writes a note whose body starts with its request key (FR-110). A failed attempt is retried, and before each retry the node
     * is searched for the key: a note that already holds it is not written again, so a reply lost after the note landed cannot
     * duplicate it. A caller that retries a write it saw fail passes the same `requestKey`; the search then runs before the first
     * attempt too.
     */
    async appendNote(nodeId: Id, body: string, { replyTo = null, requestKey }: { replyTo?: Id | null; requestKey?: string } = {}) {
      const key = requestKey ?? crypto.randomUUID();
      if (!/^[A-Za-z0-9-]+$/.test(key)) throw new StoreError(`request key "${key}" must be letters, digits and dashes`);
      const args: { issueId: number; body: string; replyToId?: number } = { issueId: Number(nodeId), body: `[request:${key}]\n${body}` };
      if (replyTo !== null) args.replyToId = Number(replyTo);
      for (let attempt = 1; ; attempt += 1) {
        if (attempt > 1 || requestKey !== undefined) {
          const landed = await findRequest(nodeId, key).catch((cause: unknown) => {
            throw new StoreError(`could not tell whether request ${key} landed on ${nodeId}: the search failed (${(cause as Error).message})`);
          });
          if (landed) return { id: landed.id };
        }
        try {
          const result = await mcp<{ id?: McpId | null } | null>("add_comment", args);
          return { id: idOf(result?.id) };
        } catch (error) {
          if (attempt >= WRITE_ATTEMPTS) throw error;
        }
      }
    },

    /**
     * Creates a child item under a node (FR-127): an issue whose parentId is the node, in the project's completed column, with the
     * given title and body. Returns the new issue's id as its key. create_issue's reply omits parentId (measured on the live tracker
     * on 2026-12-18), so the reply's parentId is not trusted: the item is read back with get_issue, and its parentId must be the
     * node. If the read-back shows another parent, the item is an orphan (the object model's check) and the call fails, naming it.
     * If the read-back fails, the call fails naming the item, so a caller does not make a second one. A create is one attempt with
     * no request key, and that is intended: the writer looks up existing children by fact ID before it creates (FR-122, FR-131),
     * so the adapter does not retry a create.
     */
    async createChildNode(parent: Id, { title, body }: { title: string; body: string }) {
      const { completedColumn } = await labelsOf();
      if (completedColumn === null) throw new StoreError(`project ${projectKey} has no column whose stateType is completed: no child item was created`);
      const result = await mcp<{ id?: McpId | null } | null>("create_issue", {
        projectKey,
        columnId: Number(completedColumn),
        title,
        description: body,
        parentId: Number(parent),
      });
      const id = idOf(result?.id);
      if (id === null) throw new StoreError(`create_issue returned no id for a child of ${parent}`);
      const item = await mcp<McpIssue | null>("get_issue", { issueId: Number(id) }).catch((cause: unknown) => {
        throw new StoreError(`item ${id} was created under ${parent}, but reading it back failed: ${(cause as Error).message}`);
      });
      if (idOf(item?.parentId) !== String(parent)) throw new StoreError(`item ${id} was created without parent ${parent}: it is an orphan`);
      return { id };
    },

    /**
     * Links two items with a relates link (FR-128). If the source's links already show a relates link to the target, in either
     * direction, nothing is created and that link is reported. Otherwise link_issues makes it, and the source is read back with
     * get_issue, which must show the link. link_issues' reply is not trusted: its fields may be omitted (the create's lesson,
     * FR-127). If link_issues fails, the link may or may not have landed; a retry reads first and finds it if it did, so a caller
     * may retry. One server handles its calls one at a time; two servers are not ordered, so requests from two can both
     * find no link.
     */
    async linkNodes(source: Id, target: Id): Promise<{ linkId: string; created: boolean }> {
      if (idOf(source) === idOf(target)) throw new StoreError(`item ${source} cannot be linked to itself`);
      const existing = await relatesLinkOf(source, target);
      if (existing) return { linkId: existing.id, created: false };
      await mcp("link_issues", { issueId: Number(source), kind: "relates", targetIssueId: Number(target) });
      const made = await relatesLinkOf(source, target).catch((cause: unknown) => {
        throw new StoreError(`a relates link from ${source} to ${target} was requested, but reading ${source} back failed: ${(cause as Error).message}`);
      });
      if (!made) throw new StoreError(`link_issues made no relates link from ${source} to ${target}: ${source} shows none`);
      return { linkId: made.id, created: true };
    },

    async listDocuments(filter: { parent?: Id | null } = {}) {
      const body = await rest<DocumentList>(`/projects/${projectKey}/documents`);
      let documents = asList<DocumentSummary>(body).map((row) => ({
        id: idOf(row.id),
        title: row.title ?? "",
        parent: idOf(row.parentId),
      }));
      if (filter.parent !== undefined) documents = documents.filter((d) => d.parent === idOf(filter.parent));
      return { documents, complete: Array.isArray(body) || !body.nextCursor };
    },

    async readDocument(id: Id) {
      const row = await rest<DocumentRow>(`/projects/${projectKey}/documents/${pathId(id, "the document")}`);
      return {
        id: idOf(row.id),
        title: row.title ?? "",
        parent: idOf(row.parentId),
        text: String(row.content ?? ""),
        version: row.version,
      };
    },

    /** Compare-and-set through the server's update_document; the server refuses a stale version. */
    async writeDocument(id: Id, text: string, version: Id) {
      const result = await mcp<{ version?: Id } | null>("update_document", {
        projectKey,
        documentId: Number(id),
        version,
        content: text,
      });
      return { version: result?.version };
    },

    // ---- searches: the server finds candidates; the adapter checks each candidate's text (the files adapter's rule)

    async searchNodes(text: string) {
      const ws = wordsOf(text);
      if (ws.length === 0) return { ids: [] as string[], partial: false, complete: true };
      const found = rowsOf(await mcp<McpList<McpIssue>>("search_issues", { projectKey, q: text, limit: LIMIT, view: "compact" }));
      const r = await searchItems("node", text, found.map((x) => String(x.id)));
      return { ids: r.ids, partial: r.partial, complete: found.length < LIMIT && r.complete };
    },

    async searchNotes(text: string, { nodeId }: { nodeId?: Id } = {}): Promise<{ notes: { nodeId: string; id: string }[]; partial: boolean; complete: boolean }> {
      const ws = wordsOf(text);
      if (ws.length === 0) return { notes: [] as { nodeId: string; id: string }[], partial: false, complete: true };
      let candidates: string[];
      let complete = true;
      if (nodeId !== undefined) {
        candidates = [String(nodeId)];
      } else {
        const found = rowsOf(await mcp<McpList<McpIssue>>("search_issues", { projectKey, q: text, limit: LIMIT, view: "compact" }));
        candidates = found.map((x) => String(x.id));
        complete = found.length < LIMIT;
      }
      const perNode = await mapLimit(candidates, 8, async (id) => {
        const listed = await this.listNotes(id);
        return { complete: listed.complete, notes: listed.notes.map((n) => ({ nodeId: id, id: n.id, body: n.body })) };
      });
      complete = complete && perNode.every((p) => p.complete);
      const notes = perNode
        .flatMap((p) => p.notes)
        .filter((n) => hasAll(n.body, ws))
        .map(({ nodeId: nid, id }) => ({ nodeId: nid, id }));
      return { notes, partial: false, complete };
    },

    /** Document search is the server's phrase search: the whole query, trimmed, as one substring. No word split, no fallback. */
    async searchDocuments(text: string) {
      const phrase = String(text ?? "").trim();
      if (phrase === "") return { ids: [] as string[], partial: false, complete: true };
      // The server also matches documents through their linked issues; the phrase is checked against the document's own text.
      const found = rowsOf(await mcp<McpList<McpDocumentRef>>("list_documents", { projectKey, q: phrase }));
      const reads = await mapLimit(found, 4, async (d) => ({ id: String(d.id), ...(await textOf("document", d.id)) }));
      const ids = reads
        .filter((r) => r.text.toLowerCase().includes(phrase.toLowerCase()))
        .map((r) => r.id)
        .sort();
      return { ids, partial: false, complete: found.length < LIMIT && reads.every((r) => r.complete) };
    },
  };
}
