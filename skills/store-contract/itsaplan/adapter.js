import { StoreError, asList, idOf } from "../scripts/common.js";

// ---------------------------------------------------------------- itsaplan

/**
 * The itsaplan adapter. It is the reference for the contract's semantics: the files adapter is checked
 * against it (scripts/test-parity.js). Searches use the server's own search, and the adapter checks each
 * hit's text, so `partial` is decided by the same rule the files adapter uses.
 */
export function itsaplanStore({ base, scope, key, fetchImpl = fetch }) {
  if (!scope) throw new StoreError("the itsaplan store needs a scope: the project key");
  if (!key) throw new StoreError("the itsaplan store needs an API key");
  // Accept the origin with or without the /api suffix; the routes below are added under /api.
  const origin = String(base ?? "https://itsaplan.cikang.dev").replace(/\/+$/, "").replace(/\/api$/, "");

  const rest = async (route, attempt = 0) => {
    const response = await fetchImpl(`${origin}/api${route}`, { headers: { "x-api-key": key } });
    if (!response.ok) {
      const body = await response.text();
      // Rate limited by key: wait as the server says, then retry.
      const wait = /Try again in (\d+)\s*s/.exec(body);
      if (response.status === 429 && wait && attempt < 8) {
        await new Promise((resolve) => setTimeout(resolve, (Number(wait[1]) + 1) * 1000));
        return rest(route, attempt + 1);
      }
      throw new StoreError(`GET ${route} -> ${response.status} ${body}`);
    }
    return response.json();
  };

  let rpcId = 1;
  const pause = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
  const mcp = async (name, args, attempt = 0) => {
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
    const line = raw.split("\n").map((l) => l.replace(/^data: /, "")).filter((l) => l.startsWith("{")).pop();
    if (!line) throw new StoreError(`${name}: no JSON in response (${response.status})`);
    const envelope = JSON.parse(line);
    const result = envelope.result;
    const text = (result?.content ?? []).map((c) => c.text ?? "").join("\n");
    const failure = envelope.error ? JSON.stringify(envelope.error) : result?.isError ? text : null;
    if (failure) {
      // The server rate-limits by key and says how long to wait. Wait, then retry; give up after a few tries.
      const wait = /Try again in (\d+)\s*s/.exec(failure);
      if (wait && attempt < 8) {
        await pause((Number(wait[1]) + 1) * 1000);
        return mcp(name, args, attempt + 1);
      }
      throw new StoreError(`${name}: ${failure.slice(0, 300)}`);
    }
    try {
      return JSON.parse(text);
    } catch {
      return { raw: text };
    }
  };

  // Labels are names in the contract and ids in itsaplan. The project's label list is read once per store.
  let labelMaps = null;
  const labelsOf = async () => {
    if (!labelMaps) {
      const project = await mcp("get_project", { projectKey: scope });
      const list = project.labels ?? [];
      // A column's state type, in the contract's vocabulary (store-contract section 6). Column names differ per project.
      const STATE = { backlog: "backlog", unstarted: "todo", started: "in-progress", completed: "done", canceled: "canceled" };
      labelMaps = {
        byName: new Map(list.map((l) => [l.name, String(l.id)])),
        byId: new Map(list.map((l) => [String(l.id), l.name])),
        stateOf: new Map((project.columns ?? []).map((c) => [String(c.id), STATE[c.stateType] ?? null])),
      };
    }
    return labelMaps;
  };

  const toNode = (row, labels) => ({
    id: String(row.id),
    identifier: row.identifier ?? null,
    title: row.title ?? "",
    parent: idOf(row.parentId),
    labels: (row.labelIds ?? []).map((id) => labels.byId.get(String(id))).filter(Boolean).sort(),
    state: labels.stateOf.get(String(row.columnId)) ?? null,
    initiative: row.initiativeId === null || row.initiativeId === undefined ? null : String(row.initiativeId),
  });

  /** One page of issues for list_issues: at most 500, so `complete` is false at the cap. */
  const LIMIT = 500;
  async function listIssueRows(filter) {
    const labels = await labelsOf();
    const labelIds = [];
    for (const name of filter.labels ?? []) {
      const id = labels.byName.get(name);
      if (!id) return null; // a label the project does not have matches nothing
      labelIds.push(id);
    }
    const args = { projectKey: scope, limit: LIMIT };
    if (filter.includeArchived) args.includeArchived = "true";
    if (filter.parent !== undefined && filter.parent !== null) args.parentId = Number(filter.parent);
    if (labelIds.length) args.labelIds = labelIds.join(",");
    let rows = asList(await mcp("list_issues", args));
    if (filter.parent !== undefined) rows = rows.filter((r) => idOf(r.parentId) === idOf(filter.parent));
    return { rows, labels, complete: rows.length < LIMIT };
  }

  /** Every note on a node, through the feed (the same reader as listNotes). Paged; `complete` is false if the cursor stops. */
  async function feedNotes(nodeId) {
    const seen = new Set();
    const rows = [];
    let cursor = null;
    let complete = false;
    for (let page = 0; page < 40; page += 1) {
      const query = cursor ? `?limit=500&cursor=${encodeURIComponent(JSON.stringify(cursor))}` : "?limit=500";
      const body = await rest(`/issues/${nodeId}/feed${query}`);
      const batch = asList(body);
      let fresh = 0;
      for (const row of batch) {
        const rowKey = String(row.id);
        if (seen.has(rowKey)) continue;
        seen.add(rowKey);
        fresh += 1;
        rows.push(row);
      }
      const next = Array.isArray(body) ? null : (body.nextCursor ?? null);
      if (!next) {
        complete = true;
        break;
      }
      if (batch.length === 0 || fresh === 0 || JSON.stringify(next) === JSON.stringify(cursor)) break;
      cursor = next;
    }
    const notes = rows
      .filter((row) => (row.kind ?? "comment") === "comment")
      .map((row) => ({
        id: String(row.id),
        body: String(row.body ?? row.comment_html ?? ""),
        replyTo: idOf(row.replyToId),
        createdAt: row.createdAt ?? null,
      }));
    return { notes, complete };
  }

  /** Every comment on an issue, replies included, following the cursor. */
  async function allComments(issueId) {
    const out = [];
    const seen = new Set();
    let cursor;
    for (let page = 0; page < 200; page += 1) {
      const before = out.length;
      const r = await mcp("list_issue_activity", { issueId: Number(issueId), filter: "comments", limit: 100, ...(cursor ? { cursor } : {}) });
      const add = (row, replyTo) => {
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
  async function textOf(kind, id) {
    if (kind === "node") {
      const issue = await mcp("get_issue", { issueId: Number(id) });
      const comments = await feedNotes(id);
      const text = [issue.identifier ?? "", issue.title ?? "", issue.description ?? "", ...comments.notes.map((c) => c.body)].join("\n");
      return { text, complete: comments.complete };
    }
    const doc = await rest(`/projects/${scope}/documents/${id}`);
    return { text: `${doc.title ?? ""}\n${doc.content ?? ""}`, complete: true };
  }

  const wordsOf = (text) => String(text ?? "").trim().split(/\s+/).filter(Boolean);
  const hasAll = (text, ws) => ws.every((w) => text.toLowerCase().includes(w.toLowerCase()));

  const rowsOf = (r) => (Array.isArray(r) ? r : (r.issues ?? r.items ?? r.results ?? r.documents ?? []));

  /** Runs fn over items, at most n at a time. Keeps the order of the results. */
  async function mapLimit(items, n, fn) {
    const out = new Array(items.length);
    let i = 0;
    await Promise.all(Array.from({ length: Math.min(n, items.length) }, async () => {
      while (i < items.length) {
        const k = i;
        i += 1;
        out[k] = await fn(items[k]);
      }
    }));
    return out;
  }

  /**
   * The contract's rule, applied to the candidates the server returns. The server's search is a superset:
   * it also returns some items for text that is in their subtasks or labels (probed in the parity test), so the
   * rule is applied to each item's own text here. If some items hold every word, those are the result with
   * `partial: false`. If none does, the items that hold some word are returned with `partial: true`.
   * `complete` is false when an item's text could not be read in full.
   */
  async function searchItems(kind, text, candidates) {
    const ws = wordsOf(text);
    if (ws.length === 0) return { ids: [], partial: false, complete: true };
    const reads = await mapLimit(candidates, 4, async (id) => ({ id, ...(await textOf(kind, id)) }));
    const complete = reads.every((r) => r.complete);
    const all = reads.filter((r) => hasAll(r.text, ws)).map((r) => r.id);
    if (all.length > 0) return { ids: all.sort(), partial: false, complete };
    const some = reads.filter((r) => ws.some((w) => r.text.toLowerCase().includes(w.toLowerCase()))).map((r) => r.id);
    return { ids: some.sort(), partial: true, complete };
  }

  return {
    kind: "itsaplan",
    describe: () => `itsaplan project ${scope}`,

    async listNodes(filter = {}) {
      const r = await listIssueRows(filter);
      if (r === null) return { nodes: [], complete: true };
      return { nodes: r.rows.map((row) => toNode(row, r.labels)), complete: r.complete };
    },

    async readNode(id) {
      const row = await rest(`/issues/${id}`);
      return { id: idOf(row.id), title: row.title ?? "", parent: idOf(row.parentId), body: String(row.description ?? "") };
    },

    /** Notes on a node: the feed, paged (see feedNotes). */
    async listNotes(nodeId) {
      return feedNotes(nodeId);
    },

    async appendNote(nodeId, body, { replyTo = null } = {}) {
      const args = { issueId: Number(nodeId), body };
      if (replyTo !== null) args.replyToId = Number(replyTo);
      const result = await mcp("add_comment", args);
      return { id: idOf(result?.id) };
    },

    async listDocuments(filter = {}) {
      const body = await rest(`/projects/${scope}/documents`);
      let documents = asList(body).map((row) => ({ id: idOf(row.id), title: row.title ?? "", parent: idOf(row.parentId) }));
      if (filter.parent !== undefined) documents = documents.filter((d) => d.parent === idOf(filter.parent));
      return { documents, complete: Array.isArray(body) || !body.nextCursor };
    },

    async readDocument(id) {
      const row = await rest(`/projects/${scope}/documents/${id}`);
      return {
        id: idOf(row.id),
        title: row.title ?? "",
        parent: idOf(row.parentId),
        text: String(row.content ?? ""),
        version: row.version,
      };
    },

    /** Compare-and-set through the server's update_document; the server refuses a stale version. */
    async writeDocument(id, text, version) {
      const result = await mcp("update_document", { projectKey: scope, documentId: Number(id), version, content: text });
      return { version: result?.version };
    },

    // ---- searches: the server finds candidates; the adapter checks each candidate's text (the files adapter's rule)

    async searchNodes(text) {
      const ws = wordsOf(text);
      if (ws.length === 0) return { ids: [], partial: false, complete: true };
      const found = rowsOf(await mcp("search_issues", { projectKey: scope, q: text, limit: LIMIT, view: "compact" }));
      const r = await searchItems("node", text, found.map((x) => String(x.id)));
      return { ids: r.ids, partial: r.partial, complete: found.length < LIMIT && r.complete };
    },

    async searchNotes(text, { nodeId } = {}) {
      const ws = wordsOf(text);
      if (ws.length === 0) return { notes: [], partial: false, complete: true };
      let candidates;
      let complete = true;
      if (nodeId !== undefined) {
        candidates = [String(nodeId)];
      } else {
        const found = rowsOf(await mcp("search_issues", { projectKey: scope, q: text, limit: LIMIT, view: "compact" }));
        candidates = found.map((x) => String(x.id));
        complete = found.length < LIMIT;
      }
      const perNode = await mapLimit(candidates, 8, async (id) => {
        const listed = await this.listNotes(id);
        return { complete: listed.complete, notes: listed.notes.map((n) => ({ nodeId: id, id: n.id, body: n.body })) };
      });
      complete = complete && perNode.every((p) => p.complete);
      const notes = perNode.flatMap((p) => p.notes).filter((n) => hasAll(n.body, ws)).map(({ nodeId: nid, id }) => ({ nodeId: nid, id }));
      return { notes, partial: false, complete };
    },

    /** Document search is the server's phrase search: the whole query, trimmed, as one substring. No word split, no fallback. */
    async searchDocuments(text) {
      const phrase = String(text ?? "").trim();
      if (phrase === "") return { ids: [], partial: false, complete: true };
      // The server also matches documents through their linked issues; the phrase is checked against the document's own text.
      const found = rowsOf(await mcp("list_documents", { projectKey: scope, q: phrase }));
      const reads = await mapLimit(found, 4, async (d) => ({ id: String(d.id), ...(await textOf("document", d.id)) }));
      const ids = reads.filter((r) => r.text.toLowerCase().includes(phrase.toLowerCase())).map((r) => r.id).sort();
      return { ids, partial: false, complete: found.length < LIMIT && reads.every((r) => r.complete) };
    },
  };
}
