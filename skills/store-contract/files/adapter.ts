import { spawnSync } from "node:child_process";
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { Database } from "bun:sqlite";
import { and, asc, eq, inArray, isNull, sql, type SQL } from "drizzle-orm";
import { drizzle } from "drizzle-orm/bun-sqlite";
import { StoreError, idOf } from "../scripts/common.js";
import { entries, labels as labelTable } from "./schema";

// ---------------------------------------------------------------- files

/**
 * Layout under <dir>:
 *   study-store.json           the folder marker: { format, created }
 *   nodes/<id>.md              frontmatter: id, title, parent, labels; body = the node's body
 *   notes/<nodeId>/<id>.md     frontmatter: id, nodeId, seq, replyTo, createdAt, author; body = the note's body.
 *                              A new note's id is <nodeId>-<seq>-r<8 hex>, so two copies of a store cannot name one file
 *   documents/<id>.md          frontmatter: id, title, parent, version; body = the document's text
 *   index.sqlite               derived: FTS5 over the bodies, plus entries and labels. Rebuilt from the files.
 *   .lock                      the pid of the one writer, while a write is in progress
 * Frontmatter is one `key: <JSON>` per line, so a colon or a quote in a value is safe.
 *
 * The Markdown files are the source of truth. A single item is read from its file. Listings and searches
 * come from the index, which is checked against the files every time the store is opened, so a file
 * edited by hand is picked up.
 */
const MARKER = "study-store.json";
const FORMAT = "study-store/2";
const SAFE_ID = /^[A-Za-z0-9._-]+$/;

/** An id as callers give it: a string, or a number that is written as its string form. */
type Id = string | number;
/** The index kinds: a node, a document, or a note (keyed `<nodeId>/<noteId>`). */
type Kind = "node" | "document" | "note";
/** Frontmatter as parsed from a file: each value is the JSON the file holds. */
type Frontmatter = Record<string, any>;
/** The filters list_issues and list_documents take: parent (exact, null for roots), labels (all must match). */
interface Filter {
  parent?: Id | null;
  labels?: Id[];
  includeArchived?: boolean;
}
interface Note {
  seq: number;
  id: string;
  body: string;
  replyTo: string | null;
  createdAt: string;
  author: string | null;
}
/** One index row, as putRows writes it. */
interface IndexRow {
  parent?: string | null;
  title?: string | null;
  version?: number | null;
  hash?: string | null;
  labels?: Id[];
  text: string;
  archived?: boolean;
  state?: string | null;
  initiative?: string | null;
}

export function filesStoreInitialised(dir: string | undefined): boolean {
  return dir !== undefined && fs.existsSync(path.join(path.resolve(dir), MARKER));
}

export function initFilesStore(dir: string): string {
  const root = path.resolve(dir);
  for (const d of [root, path.join(root, "nodes"), path.join(root, "documents"), path.join(root, "notes")]) {
    fs.mkdirSync(d, { recursive: true });
  }
  const marker = path.join(root, MARKER);
  if (!fs.existsSync(marker)) {
    fs.writeFileSync(marker, `${JSON.stringify({ format: FORMAT, created: new Date().toISOString() }, null, 2)}\n`, "utf8");
  }
  return root;
}

/** The three lines git leaves in an unresolved merge, each at the start of a line and in this order. */
const CONFLICT = /^<<<<<<< [\s\S]*?^=======\r?$[\s\S]*?^>>>>>>> /m;

/** Refuses text read from, or about to be written to, a store file that holds unresolved conflict markers. */
function refuseConflict(text: string, what: string): void {
  if (CONFLICT.test(text)) throw new StoreError(`${what} holds git conflict markers: resolve the conflict, or indent the marker lines if they are a quotation`);
}

/** A store file's text. A conflicted file is never read as content. */
function readText(file: string): string {
  const text = fs.readFileSync(file, "utf8");
  refuseConflict(text, file);
  return text;
}

/** Who a new note is by: CKSTACK_AUTHOR, else git's user.name at the store, else the operating system's user. */
function authorOf(root: string): string | null {
  const named = process.env.CKSTACK_AUTHOR?.trim();
  if (named) return named;
  const git = spawnSync("git", ["config", "user.name"], { cwd: root, encoding: "utf8" });
  if (git.status === 0 && git.stdout.trim()) return git.stdout.trim();
  try {
    return os.userInfo().username || null;
  } catch {
    return null;
  }
}

function parseFront(text: string): { meta: Frontmatter; body: string } {
  // A checkout with core.autocrlf=true puts CRLF in node files on Windows; read them as LF.
  const m = text.replace(/\r\n/g, "\n").match(/^---\n([\s\S]*?)\n---\n([\s\S]*)$/);
  if (!m) throw new StoreError("file has no frontmatter");
  const meta: Frontmatter = {};
  for (const line of m[1].split("\n")) {
    const i = line.indexOf(": ");
    if (i > 0) meta[line.slice(0, i)] = JSON.parse(line.slice(i + 2));
  }
  let body = m[2];
  if (body.endsWith("\n")) body = body.slice(0, -1);
  return { meta, body };
}

function renderFront(meta: Frontmatter, body: string): string {
  const head = Object.entries(meta).map(([k, v]) => `${k}: ${JSON.stringify(v)}`).join("\n");
  return `---\n${head}\n---\n${body}\n`;
}

const hashOf = (text: string): string => crypto.createHash("sha256").update(text).digest("hex");
const mdFiles = (dir: string): string[] => (fs.existsSync(dir) ? fs.readdirSync(dir).filter((f) => f.endsWith(".md")).sort() : []);

/** A point in a write where a test can make it fail (FR-110). Test only: the store never passes a fault itself. */
export type FaultPoint = "after-file" | "after-index";

export function filesStore({ dir, testFault }: { dir: string; testFault?: FaultPoint }) {
  const root = path.resolve(dir);
  const nodesDir = path.join(root, "nodes");
  const docsDir = path.join(root, "documents");
  const notesDir = path.join(root, "notes");
  const lockPath = path.join(root, ".lock");
  // The bun:sqlite handle is the client; db is Drizzle over it. DDL, PRAGMA and the FTS5 queries stay raw SQL.
  const client = new Database(path.join(root, "index.sqlite"));
  const db = drizzle(client);
  // A statement that finds the index held by another session waits up to 30 seconds (SQLITE_BUSY is retried), rather than failing.
  client.exec("PRAGMA busy_timeout = 30000");

  const safe = (id: Id): string => {
    const s = String(id);
    if (!SAFE_ID.test(s)) throw new StoreError(`id "${s}" cannot be a file name (letters, digits, dot, dash, underscore)`);
    return s;
  };
  const fileFor = {
    node: (id: Id): string => path.join(nodesDir, `${safe(id)}.md`),
    document: (id: Id): string => path.join(docsDir, `${safe(id)}.md`),
    note: (nodeId: Id, id: Id): string => path.join(notesDir, safe(nodeId), `${safe(id)}.md`),
  };

  // ---- the files, read for one item or one node's notes

  const nodeIdentifier = (id: Id): string | null => {
    const file = fileFor.node(id);
    return fs.existsSync(file) ? (parseFront(readText(file)).meta.identifier ?? null) : null;
  };

  function notesOf(nodeId: Id): Note[] {
    const dir = path.join(notesDir, safe(nodeId));
    return mdFiles(dir)
      .map((f) => {
        const { meta, body } = parseFront(readText(path.join(dir, f)));
        return { seq: Number(meta.seq), id: String(meta.id), body, replyTo: meta.replyTo ?? null, createdAt: meta.createdAt, author: meta.author ?? null };
      })
      // Two merged copies can hold the same seq, so the time and then the id settle the order.
      .sort((a, b) => a.seq - b.seq || String(a.createdAt).localeCompare(String(b.createdAt)) || a.id.localeCompare(b.id));
  }

  /** A node's searchable text, as itsaplan's search sees an issue: identifier, title, body and comments. */
  function nodeText(nodeId: Id, nodeFileText: string): string {
    const { meta, body } = parseFront(nodeFileText);
    const comments = notesOf(nodeId).map((n) => n.body);
    return [meta.identifier ?? "", meta.title ?? "", body, ...comments].join("\n");
  }

  // ---- the index, derived from the files

  function removeRows(kind: Kind, key: string): void {
    db.delete(entries).where(and(eq(entries.kind, kind), eq(entries.id, key))).run();
    db.delete(labelTable).where(and(eq(labelTable.kind, kind), eq(labelTable.id, key))).run();
    db.run(sql`DELETE FROM fts WHERE kind = ${kind} AND id = ${key}`);
  }

  function putRows(kind: Kind, key: string, { parent, title, version, hash, labels = [], text, archived = false, state = null, initiative = null }: IndexRow): void {
    removeRows(kind, key);
    db.insert(entries).values({ kind, id: key, parent: parent ?? null, title: title ?? null, version: version ?? null, hash: hash ?? null, archived: archived ? 1 : 0, state: state ?? null, initiative: initiative ?? null }).run();
    for (const label of labels) db.insert(labelTable).values({ kind, id: key, label: String(label) }).run();
    db.run(sql`INSERT INTO fts (kind, id, body) VALUES (${kind}, ${key}, ${text})`);
  }

  function indexNode(nodeId: Id): void {
    const file = fileFor.node(nodeId);
    if (!fs.existsSync(file)) {
      removeRows("node", String(nodeId));
      return;
    }
    const text = readText(file);
    const { meta } = parseFront(text);
    const full = nodeText(nodeId, text);
    putRows("node", String(nodeId), { parent: idOf(meta.parent), title: meta.title ?? "", version: null, hash: hashOf(full), labels: meta.labels ?? [], text: full, archived: meta.archived === true, state: meta.state ?? null, initiative: meta.initiative ?? null });
  }

  function indexNote(nodeId: Id, noteId: Id, file: string): void {
    const text = readText(file);
    const { body } = parseFront(text);
    putRows("note", `${nodeId}/${noteId}`, { parent: String(nodeId), title: null, version: null, hash: hashOf(text), text: body });
  }

  function indexDocument(id: Id): void {
    const file = fileFor.document(id);
    const text = readText(file);
    const { meta, body } = parseFront(text);
    putRows("document", String(meta.id), { parent: idOf(meta.parent), title: meta.title ?? "", version: Number(meta.version), hash: hashOf(text), text: `${meta.title ?? ""}\n${body}` });
  }

  /** Brings one note's index row in line with its file: the row is removed if the file is gone. */
  function reindexNote(nodeId: Id, noteId: Id): void {
    const file = fileFor.note(nodeId, noteId);
    if (fs.existsSync(file)) indexNote(nodeId, noteId, file);
    else removeRows("note", `${nodeId}/${noteId}`);
  }

  /** Brings one document's index row in line with its file: the row is removed if the file is gone. */
  function reindexDocument(id: Id): void {
    if (fs.existsSync(fileFor.document(id))) indexDocument(id);
    else removeRows("document", String(id));
  }

  /** Brings the index in line with the files: reindexes what changed and drops rows whose files are gone. */
  function reconcile(): void {
    const seen: Record<Kind, Set<string>> = { node: new Set(), document: new Set(), note: new Set() };
    const row = (kind: Kind, key: string) => db.select({ hash: entries.hash }).from(entries).where(and(eq(entries.kind, kind), eq(entries.id, key))).get();
    for (const f of mdFiles(nodesDir)) {
      const nodeId = f.slice(0, -3);
      seen.node.add(nodeId);
      const text = readText(path.join(nodesDir, f));
      const full = nodeText(nodeId, text);
      const current = row("node", nodeId);
      if (!current || current.hash !== hashOf(full)) indexNode(nodeId);
    }
    for (const f of mdFiles(docsDir)) {
      const id = f.slice(0, -3);
      seen.document.add(id);
      const text = readText(path.join(docsDir, f));
      const current = row("document", id);
      if (!current || current.hash !== hashOf(text)) indexDocument(id);
    }
    if (fs.existsSync(notesDir)) {
      for (const d of fs.readdirSync(notesDir).sort()) {
        for (const f of mdFiles(path.join(notesDir, d))) {
          const key = `${d}/${f.slice(0, -3)}`;
          seen.note.add(key);
          const file = path.join(notesDir, d, f);
          const text = readText(file);
          const current = row("note", key);
          if (!current || current.hash !== hashOf(text)) indexNote(d, f.slice(0, -3), file);
        }
      }
    }
    for (const kind of Object.keys(seen) as Kind[]) {
      // id is the primary key, which putRows always writes as a string; the schema types the column as nullable.
      for (const r of db.select({ id: entries.id }).from(entries).where(eq(entries.kind, kind)).all()) {
        const id = r.id as string;
        if (!seen[kind].has(id)) removeRows(kind, id);
      }
    }
  }

  // ---- search: every word must match (substring, case-insensitive); with no full match, the items that
  // match some word are returned and flagged `partial`. Notes never fall back: they are matched whole.

  const words = (text: string): string[] => String(text ?? "").trim().split(/\s+/).filter(Boolean);

  // The FTS5 queries stay raw SQL (DEC-004). Three or more characters use the trigram MATCH; shorter ones use instr().
  function ftsIds(kind: Kind, text: string): string[] {
    const rows = [...text].length >= 3
      ? db.all<{ id: string }>(sql`SELECT id FROM fts WHERE kind = ${kind} AND fts MATCH ${`"${text.replace(/"/g, '""')}"`}`)
      : db.all<{ id: string }>(sql`SELECT id FROM fts WHERE kind = ${kind} AND instr(lower(body), lower(${text})) > 0`);
    return rows.map((r) => r.id);
  }

  function idsMatching(kind: Kind, word: string): Set<string> {
    return new Set(ftsIds(kind, word));
  }

  /** Document search: the whole trimmed query, as one case-insensitive substring. */
  function phrase(kind: Kind, text: string): { ids: string[]; partial: boolean } {
    const q = String(text ?? "").trim();
    if (q === "") return { ids: [], partial: false };
    return { ids: ftsIds(kind, q).sort(), partial: false };
  }

  function search(kind: Kind, text: string, { fallback = true, nodeId }: { fallback?: boolean; nodeId?: Id } = {}): { ids: string[]; partial: boolean } {
    const ws = words(text);
    if (ws.length === 0) return { ids: [], partial: false };
    const sets = ws.map((w) => idsMatching(kind, w));
    let both = sets[0];
    for (const s of sets.slice(1)) both = new Set([...both].filter((x) => s.has(x)));
    let ids = [...both];
    let partial = false;
    if (ids.length === 0 && fallback) {
      partial = true;
      ids = [...new Set(sets.flatMap((s) => [...s]))];
    }
    if (nodeId !== undefined) ids = ids.filter((k) => k.startsWith(`${safe(nodeId)}/`));
    return { ids: ids.sort(), partial };
  }

  // Filters over the index: parent (exact) and labels (all must match), as list_issues does.
  function listRows(kind: Kind, { parent, labels = [], includeArchived = false }: Filter = {}) {
    const conds: SQL[] = [eq(entries.kind, kind)];
    if (kind === "node" && !includeArchived) conds.push(eq(entries.archived, 0));
    if (parent !== undefined) conds.push(parent === null ? isNull(entries.parent) : eq(entries.parent, String(parent)));
    for (const label of labels) {
      conds.push(inArray(entries.id, db.select({ id: labelTable.id }).from(labelTable).where(and(eq(labelTable.kind, kind), eq(labelTable.label, String(label))))));
    }
    const rows = db.select({ id: entries.id, parent: entries.parent, title: entries.title, state: entries.state, initiative: entries.initiative }).from(entries).where(and(...conds)).orderBy(entries.id).all();
    return rows.map((r) => {
      const id = r.id as string; // the primary key, always written as a string (see reconcile)
      return {
        id,
        parent: r.parent,
        title: r.title,
        state: r.state ?? null,
        initiative: r.initiative ?? null,
        labels: db.select({ label: labelTable.label }).from(labelTable).where(and(eq(labelTable.kind, kind), eq(labelTable.id, id))).orderBy(asc(labelTable.label)).all().map((x) => x.label),
      };
    });
  }

  // ---- writes take the lock; two writers cannot both hold it, and a lock left by a dead process is taken over

  const alive = (pid: number): boolean => {
    try {
      process.kill(pid, 0);
      return true;
    } catch (error) {
      return (error as { code?: string }).code === "EPERM";
    }
  };
  // A writer that finds the lock held by a live process waits for it, without blocking the event loop, up to LOCK_WAIT_MS,
  // then fails. The open-time rebuild cannot await, so it waits by blocking (takeLockSync) for the same bound.
  const LOCK_WAIT_MS = 30_000;
  const LOCK_POLL_MS = 10;
  const sleepCell = new Int32Array(new SharedArrayBuffer(4));

  /**
   * One attempt at the lock. Returns null when it is taken; otherwise the pid of the live writer holding it, or 0
   * when a stale lock was just cleared or released (try again).
   */
  function tryTakeLock(): number | null {
    // The pid goes into a temporary file, which is hard-linked to the lock path. The lock appears already holding its
    // pid, so a waiter never reads an empty lock.
    const tmp = path.join(root, `.lock.${process.pid}.${crypto.randomUUID()}.tmp`);
    fs.writeFileSync(tmp, String(process.pid), { flag: "wx" });
    try {
      fs.linkSync(tmp, lockPath);
      return null;
    } catch (error) {
      if ((error as { code?: string }).code !== "EEXIST") throw error;
    } finally {
      fs.rmSync(tmp, { force: true });
    }
    let text: string;
    try {
      text = fs.readFileSync(lockPath, "utf8");
    } catch (error) {
      if ((error as { code?: string }).code === "ENOENT") return 0;
      throw error;
    }
    const pid = Number(text.trim());
    if (pid && alive(pid)) return pid;
    // The writer is gone: remove its lock, unless another writer has already replaced it.
    try {
      if (fs.readFileSync(lockPath, "utf8") === text) fs.rmSync(lockPath, { force: true });
    } catch {
      // already gone
    }
    return 0;
  }

  const lockTimeout = (pid: number): StoreError => new StoreError(`timed out after ${LOCK_WAIT_MS / 1000} s waiting for the writer (pid ${pid}) to finish in ${root}`);

  /** Takes the lock, waiting without blocking the event loop. */
  async function takeLock(): Promise<void> {
    const deadline = Date.now() + LOCK_WAIT_MS;
    for (let holder = tryTakeLock(); holder !== null; holder = tryTakeLock()) {
      if (holder && Date.now() >= deadline) throw lockTimeout(holder);
      await new Promise((resolve) => setTimeout(resolve, LOCK_POLL_MS));
    }
  }

  /** Takes the lock, waiting by blocking the thread. Only the open-time rebuild uses it, because createStore is synchronous. */
  function takeLockSync(): void {
    const deadline = Date.now() + LOCK_WAIT_MS;
    for (let holder = tryTakeLock(); holder !== null; holder = tryTakeLock()) {
      if (holder && Date.now() >= deadline) throw lockTimeout(holder);
      Atomics.wait(sleepCell, 0, 0, LOCK_POLL_MS);
    }
  }

  const releaseLock = (): void => {
    fs.rmSync(lockPath, { force: true });
  };

  /**
   * Runs fn while holding the lock. A free lock is taken, and fn runs, before this call returns, so an uncontended write
   * lands in the order it was called: a read sent after it sees it. Only a lock held by a live writer makes the call wait.
   * fn is synchronous, so the lock is never held across an await.
   */
  async function locked<T>(fn: () => T): Promise<T> {
    let holder = tryTakeLock();
    while (holder === 0) holder = tryTakeLock(); // a stale lock was just cleared: take the lock again without yielding
    if (holder !== null) await takeLock();
    try {
      return fn();
    } finally {
      releaseLock();
    }
  }

  function writeFile(file: string, text: string, { exclusive = false }: { exclusive?: boolean } = {}): void {
    fs.mkdirSync(path.dirname(file), { recursive: true });
    if (exclusive) {
      fs.writeFileSync(file, text, { encoding: "utf8", flag: "wx" });
      return;
    }
    const tmp = `${file}.tmp`;
    fs.writeFileSync(tmp, text, "utf8");
    fs.renameSync(tmp, file);
  }

  let author: string | null | undefined;
  const noteAuthor = (): string | null => (author === undefined ? (author = authorOf(root)) : author);

  // The test-only fault (FR-110): the named point throws once, so the write in progress fails there.
  let fault = testFault;
  const checkpoint = (point: FaultPoint): void => {
    if (fault !== point) return;
    fault = undefined;
    throw new StoreError(`injected write fault ${point} in ${root}`);
  };

  /**
   * Runs one write under the lock (FR-110). `files` are the files it may create or replace; `reindex` rebuilds the index rows
   * it may have touched, from the files as they now are. If the write throws, each file goes back to its previous bytes (or is
   * removed if it did not exist), the rows are rebuilt from those files, and the error is rethrown. If the rollback itself fails,
   * the error says so; the next open reconciles the index with the files.
   */
  function unitOfWork<T>(files: string[], reindex: () => void, run: () => T): T {
    const before = files.map((file) => ({ file, previous: fs.existsSync(file) ? fs.readFileSync(file, "utf8") : null }));
    try {
      return run();
    } catch (error) {
      const messageOf = (e: unknown): string => (e instanceof Error ? e.message : String(e));
      try {
        for (const { file, previous } of before.reverse()) {
          fs.rmSync(`${file}.tmp`, { force: true });
          if (previous === null) fs.rmSync(file, { force: true });
          else fs.writeFileSync(file, previous, "utf8");
        }
        reindex();
      } catch (rollback) {
        throw new StoreError(`write failed (${messageOf(error)}) and could not be put back in ${root}: ${messageOf(rollback)}`);
      }
      throw error;
    }
  }

  // An index of another schema version is derived from the files, so it is dropped and rebuilt. The schema and the rebuild
  // run under the folder lock, so they do not race a write in another session.
  // Trigram tokens give case-insensitive substring matching (the itsaplan search rule). Words shorter than three
  // characters cannot use a trigram, so they are matched with instr() over the same indexed text.
  const SCHEMA = 5;
  takeLockSync();
  try {
    if ((client.prepare("PRAGMA user_version").get() as { user_version: number }).user_version !== SCHEMA) {
      client.exec("DROP TABLE IF EXISTS fts; DROP TABLE IF EXISTS labels; DROP TABLE IF EXISTS entries;");
    }
    client.exec(`
      CREATE TABLE IF NOT EXISTS entries (kind TEXT, id TEXT, parent TEXT, title TEXT, version INTEGER, hash TEXT, archived INTEGER DEFAULT 0, state TEXT, initiative TEXT, PRIMARY KEY (kind, id));
      CREATE TABLE IF NOT EXISTS labels (kind TEXT, id TEXT, label TEXT, PRIMARY KEY (kind, id, label));
      CREATE VIRTUAL TABLE IF NOT EXISTS fts USING fts5(kind UNINDEXED, id UNINDEXED, body, tokenize = 'trigram');
      PRAGMA user_version = ${SCHEMA};
    `);
    reconcile();
  } finally {
    releaseLock();
  }

  return {
    kind: "files",
    root,
    describe: (): string => `files store ${root} (Markdown bodies, SQLite FTS5 index)`,

    async listNodes(filter: Filter = {}) {
      return { nodes: listRows("node", filter).map((r) => ({ id: r.id, identifier: nodeIdentifier(r.id), title: r.title ?? "", parent: idOf(r.parent), labels: r.labels, state: r.state, initiative: r.initiative })), complete: true };
    },

    async readNode(id: Id) {
      const file = fileFor.node(id);
      if (!fs.existsSync(file)) throw new StoreError(`node ${id} not found in ${root}`);
      const { meta, body } = parseFront(readText(file));
      return { id: String(meta.id), title: meta.title ?? "", parent: idOf(meta.parent), body };
    },

    async listNotes(nodeId: Id) {
      return { notes: notesOf(nodeId).map(({ seq, ...n }) => n), complete: true };
    },

    async appendNote(nodeId: Id, body: string, { replyTo = null }: { replyTo?: Id | null } = {}) {
      refuseConflict(String(body), "the note");
      return locked(() => {
        const seq = (notesOf(nodeId).at(-1)?.seq ?? 0) + 1;
        const id = `${safe(nodeId)}-${seq}-r${crypto.randomBytes(4).toString("hex")}`;
        const file = fileFor.note(nodeId, id);
        return unitOfWork([file], () => { reindexNote(nodeId, id); indexNode(nodeId); }, () => {
          writeFile(file, renderFront({ id, nodeId: String(nodeId), seq, replyTo: idOf(replyTo), createdAt: new Date().toISOString(), author: noteAuthor() }, String(body)), { exclusive: true });
          checkpoint("after-file");
          indexNote(nodeId, id, file);
          indexNode(nodeId);
          checkpoint("after-index");
          return { id };
        });
      });
    },

    async listDocuments(filter: Filter = {}) {
      return { documents: listRows("document", filter).map((r) => ({ id: r.id, title: r.title ?? "", parent: idOf(r.parent) })), complete: true };
    },

    async readDocument(id: Id) {
      const file = fileFor.document(id);
      if (!fs.existsSync(file)) throw new StoreError(`document ${id} not found in ${root}`);
      const { meta, body } = parseFront(readText(file));
      return { id: String(meta.id), title: meta.title ?? "", parent: idOf(meta.parent), text: body, version: Number(meta.version) };
    },

    async writeDocument(id: Id, text: string, version: Id) {
      refuseConflict(String(text), "the document");
      return locked(() => {
        const file = fileFor.document(id);
        if (!fs.existsSync(file)) throw new StoreError(`document ${id} not found in ${root}`);
        const { meta } = parseFront(readText(file));
        if (Number(version) !== Number(meta.version)) {
          throw new StoreError(`stale write to ${id}: expected version ${version}, store has ${meta.version}`);
        }
        const next = { ...meta, version: Number(meta.version) + 1 };
        return unitOfWork([file], () => reindexDocument(id), () => {
          writeFile(file, renderFront(next, String(text)));
          checkpoint("after-file");
          indexDocument(String(id));
          checkpoint("after-index");
          return { version: next.version as number };
        });
      });
    },

    // ---- searches: the same rules as the itsaplan adapter (see skills/store-contract/references/store-contract.md, section 2)

    async searchNodes(text: string) {
      return { ...search("node", text), complete: true };
    },

    async searchNotes(text: string, { nodeId }: { nodeId?: Id } = {}) {
      const r = search("note", text, { fallback: false, nodeId });
      return { notes: r.ids.map((key) => { const [n, i] = key.split("/"); return { nodeId: n, id: i }; }), partial: false, complete: true };
    },

    async searchDocuments(text: string) {
      return { ...phrase("document", text), complete: true };
    },

    // ---- outside the contract (section 5): the store's own tools create nodes, documents and notes

    async createNode({ id, identifier = null, title = "", parent = null, labels = [], body = "", archived = false, state = null, initiative = null }: { id: Id; identifier?: string | null; title?: string; parent?: Id | null; labels?: Id[]; body?: string; archived?: boolean; state?: Id | null; initiative?: Id | null }) {
      return locked(() => {
        const file = fileFor.node(id);
        const meta = { id: String(id), identifier, title, parent: idOf(parent), labels: labels.map(String), archived: archived === true, ...(state ? { state: String(state) } : {}), ...(initiative ? { initiative: String(initiative) } : {}) };
        return unitOfWork([file], () => indexNode(String(id)), () => {
          writeFile(file, renderFront(meta, String(body)), { exclusive: true });
          checkpoint("after-file");
          indexNode(String(id));
          checkpoint("after-index");
          return { id: String(id) };
        });
      });
    },

    async createDocument({ id, title = "", parent = null, text = "", version = 1 }: { id: Id; title?: string; parent?: Id | null; text?: string; version?: Id }) {
      return locked(() => {
        const file = fileFor.document(id);
        return unitOfWork([file], () => reindexDocument(id), () => {
          writeFile(file, renderFront({ id: String(id), title, parent: idOf(parent), version: Number(version) }, String(text)), { exclusive: true });
          checkpoint("after-file");
          indexDocument(String(id));
          checkpoint("after-index");
          return { id: String(id) };
        });
      });
    },

    /** Writes a note. With `index: false` the caller reindexes later (a bulk import reopens the store). */
    async importNote(nodeId: Id, id: Id, body: string, replyTo: Id | null = null, { index = true }: { index?: boolean } = {}) {
      return locked(() => {
        const seq = Number(String(id).replace(/-r[0-9a-f]{8}$/, "").split("-").pop());
        const file = fileFor.note(nodeId, id);
        return unitOfWork([file], () => { if (index) { reindexNote(nodeId, id); indexNode(nodeId); } }, () => {
          writeFile(file, renderFront({ id: String(id), nodeId: String(nodeId), seq, replyTo: idOf(replyTo), createdAt: new Date().toISOString(), author: noteAuthor() }, String(body)), { exclusive: true });
          checkpoint("after-file");
          if (index) {
            indexNote(nodeId, id, file);
            indexNode(nodeId);
          }
          checkpoint("after-index");
          return { id: String(id) };
        });
      });
    },

    close(): void {
      // Drizzle prepares one statement per query and never finalizes it. On Windows an open statement keeps the
      // database file locked after close(), so the index cannot be deleted or rebuilt. Collect them before closing.
      Bun.gc(true);
      client.close();
    },
  };
}
