/**
 * The study store's MCP tools, defined once. Each tool has its name, description, Valibot input schema and handler.
 * store-mcp.ts checks each call against the schema and serves this table over stdio.
 */
import * as v from "valibot";
import { toJsonSchema } from "@valibot/to-json-schema";
import type { Store } from "./study-store.js";
import { StoreError } from "./common.js";

/** A tool's arguments: untrusted JSON, checked against the tool's schema before the handler runs. */
export type Args = Record<string, any>;

export interface StoreTool {
  readonly name: string;
  readonly description: string;
  readonly input: v.GenericSchema;
  readonly run: (store: Store, args: Args) => unknown;
}

const str = v.string();
const nullishStr = v.nullish(v.string());
const labels = v.optional(v.array(v.string()));
const storeArg = v.pipe(
  v.object({
    kind: v.picklist(["files", "itsaplan"]),
    dir: v.optional(v.string()),
    project: v.optional(v.string()),
    base: v.optional(v.string()),
    keyFile: v.optional(v.string()),
  }),
  v.description("The store this call uses: {kind:'files', dir} or {kind:'itsaplan', project, base, keyFile}. keyFile is the path of the file holding the itsaplan API key; never pass the key itself."),
);
/** Every tool takes its store first. A call without a store is refused by the server, not here. */
const withStore = (entries: v.ObjectEntries) => v.object({ store: storeArg, ...entries });

export const STORE_TOOLS: readonly StoreTool[] = [
  {
    name: "store_list_nodes",
    description: "List the nodes of the study store. Filter by parent (id or null for roots) and labels (all must match).",
    input: withStore({ parent: nullishStr, labels }),
    run: (s, a) => s.listNodes({ parent: a.parent, labels: a.labels }),
  },
  {
    name: "store_read_node",
    description: "Read one node: its title, parent and body.",
    input: withStore({ id: str }),
    run: (s, a) => s.readNode(a.id),
  },
  {
    name: "store_list_notes",
    description: "List every note on a node, in order, with replyTo and createdAt. Check `complete`.",
    input: withStore({ nodeId: str }),
    run: (s, a) => s.listNotes(a.nodeId),
  },
  {
    name: "store_append_note",
    description: "Append a note to a node. Notes are append-only; a correction is a new note with replyTo set.",
    input: withStore({ nodeId: str, body: str, replyTo: nullishStr }),
    run: (s, a) => s.appendNote(a.nodeId, a.body, { replyTo: a.replyTo ?? null }),
  },
  {
    name: "store_list_documents",
    description: "List the documents, optionally filtered by parent.",
    input: withStore({ parent: nullishStr, labels }),
    run: (s, a) => s.listDocuments({ parent: a.parent, labels: a.labels }),
  },
  {
    name: "store_read_document",
    description: "Read one document: its text and version.",
    input: withStore({ id: str }),
    run: (s, a) => s.readDocument(a.id),
  },
  {
    name: "store_write_document",
    description: "Write a document. `version` must be the version you read; a stale version is refused.",
    input: withStore({ id: str, text: str, version: v.number() }),
    run: (s, a) => s.writeDocument(a.id, a.text, a.version),
  },
  {
    name: "store_create_node",
    description: "Create a child item under a node, with a title and a body, in the project's completed column. Returns the new item's id as its key. Needs an itsaplan store: a files store refuses it.",
    input: withStore({ parent: str, title: str, body: str }),
    run: (s, a) => {
      if (!("createChildNode" in s)) throw new StoreError("store_create_node needs an itsaplan store: a files store has no child items to create");
      return s.createChildNode(a.parent, { title: a.title, body: a.body });
    },
  },
  {
    name: "store_link_nodes",
    description: "Link two items with a relates link. If a relates link between them already exists, in either direction, nothing is created. Returns the link's id and whether this call created it. Needs an itsaplan store: a files store refuses it.",
    input: withStore({ source: str, target: str }),
    run: (s, a) => {
      if (!("linkNodes" in s)) throw new StoreError("store_link_nodes needs an itsaplan store: a files store has no links between items");
      return s.linkNodes(a.source, a.target);
    },
  },
  {
    name: "store_search_nodes",
    description: "Search nodes: every word must occur (case-insensitive substring); with no full match, items with some words are returned with partial true.",
    input: withStore({ text: str }),
    run: (s, a) => s.searchNodes(a.text),
  },
  {
    name: "store_search_notes",
    description: "Search note bodies: every word must occur in one note. Optionally within one node.",
    input: withStore({ text: str, nodeId: nullishStr }),
    run: (s, a) => s.searchNotes(a.text, { nodeId: a.nodeId }),
  },
  {
    name: "store_search_documents",
    description: "Search documents: the whole query as one phrase, case-insensitive.",
    input: withStore({ text: str }),
    run: (s, a) => s.searchDocuments(a.text),
  },
];

/** The JSON Schema of a tool's input. The draft marker is left out, as tools/list never carried one. */
function inputJsonSchema(input: v.GenericSchema): Record<string, unknown> {
  const { $schema: _draft, ...schema } = toJsonSchema(input, { errorMode: "throw" });
  return schema;
}

/** The entries tools/list returns: name, description and the JSON Schema of the input. */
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
