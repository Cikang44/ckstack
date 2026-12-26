# Study store contract

`<skills>` is the folder that holds the skills: the parent of the base directory of the skill that led here (`skills/` inside ckstack). Run commands from the project's root.

The concepts a study needs, stated without any product's vocabulary. Every tool in this skill
(`validate-run.js`, `post-facts.js`, `validate-quotes.js`) reads and writes a study through these
concepts, and `<skills>/store-contract/scripts/study-store.ts` is the contract in code. A store is usable for studies when
it implements the operations in section 2 and keeps the invariants in section 3.

Two adapters ship: **itsaplan** (a project tracker, see `itsaplan-object-model.md`) and **files** (a
directory, the reference that needs no service). The protocol in `SKILL.md` does not change between
them. Only the adapter does.

**Store.** The user chooses the store for each session (store rules, "Choosing the store"); there is no default. A directory store
(`files`) is an opt-in: pass `--store files --store-dir <dir>` explicitly. It must meet the same
contract, sections 1 to 3. The scripts require `--store` and do not pick one, because no skill
assumes a store (store rules, "Choosing the store"). The protocol does not change between the two.

## 1. Concepts

| Concept | What it is | Store-neutral requirement | How a study uses it |
|---|---|---|---|
| **Scope** | A bounded set of studies: a project, a directory | every read is scoped | the run's container; `--project` (itsaplan) or `--store-dir` (files) |
| **Node** | An addressable item with a stable id, a title, an optional parent and a body | ids are opaque strings; the parent relation is a tree | the study root, charter, ledger, report pointer, decisions, tasks |
| **Role tag** | The bracketed prefix of a node's title: `[STUDY]`, `[CHARTER]`, `[LEDGER]`, `[REPORT]`, `[Dk]`, `[Tn.m]`, `[WSn]`, `[DEFERRED]`, `[REVIEW]`, `[SYNTHESIS]`, `[LEDGER-MERGE]` | a convention, so it survives any store | the validator finds scaffolding by tag |
| **Note** | An append-only remark on a node: id, body, `replyTo`, `createdAt` | never edited, never deleted once it carries a fact | comments on decisions and tasks; on the ledger only in the legacy form |
| **Fact** | A child node of the `[LEDGER]` node whose title begins with its id (`F1.7 — …`), linked to each node its `Cites` field names. The legacy form is a note on `[LEDGER]` whose body begins with its id (`**F1.7** …`) | the id is the first token; a citation names the node that holds the fact: a bare id for a legacy note, the node's key for a child node | the unit of evidence; every citation resolves to one |
| **Pointer** | A note on a `[Dk]` node containing `[LEDGER]` | a decision names where its evidence is | checked by the validator |
| **Document** | Versioned text with an id, a title and an optional parent. The parent is a document or null: documents form a tree, as nodes do | writes compare the version they read | the study map, its register, and the report (a child of the map) |
| **Register** | A `## Decision register` table in the map document: ID, Question, Outcome, Status, Basis | status is one of `proposed`, `accepted`, `superseded`, `open`; a superseded row names `replaced by Dn` | the one place a decision's state is read |
| **Report** | The deliverable: a document that is a child of the map, or the body of a `[REPORT]` node | cites facts by id | checked for citations against the ledger |

**Supersession, not edit.** A correction to a legacy fact is a new note plus a reply on the note it corrects. Nothing
that carries a fact is edited in place. A fact held as an item has no supersession yet: a changed claim under an
existing ID is refused, and nothing is superseded (not built). A decision changes status by a new register row.

## 2. Operations

The operations below are the whole surface a tool may use. `study-store.ts` implements each one.

| Operation | Returns | Notes |
|---|---|---|
| `listNodes()` | `{ nodes: [{id, identifier, title, parent, state, initiative}], complete }` | the scope's nodes, flat; `parent` is an id or null; `identifier` is the store's human key (itsaplan `PROJ-93`) or null where the store has none; `state` is one of the states in section 6, or null where the store has none; `initiative` is the id of the initiative the node belongs to, or null. An initiative groups delivery items; it is not a parent, so a node in an initiative still has its own parent (or none) |
| `readNode(id)` | `{ id, title, parent, body }` | the body is read by id, never from a list row |
| `listNotes(nodeId)` | `{ notes: [{id, body, replyTo, createdAt}], complete }` | every note on the node, not a page of them. The files store also returns `author` (null for a note written before it recorded one) |
| `appendNote(nodeId, body, {replyTo})` | `{ id }` | the write for a note: a finding, a review, a pointer, and a fact in the legacy form. A fact item is not a note: it is written with `createChildNode` and `linkNodes` (below) |
| `listDocuments()` | `{ documents: [{id, title, parent}], complete }` | |
| `readDocument(id)` | `{ id, title, parent, text, version }` | |
| `writeDocument(id, text, version)` | `{ version }` | refuses a stale `version` |
| `createChildNode(parent, {title, body})` | `{ id }` | the tool `store_create_node` (lead, FR-127). A child item under `parent`, in the project's completed column; `id` is the new item's key. itsaplan only: a files store refuses it. create_issue's reply omits `parentId`, so the adapter reads the item back with `get_issue` and requires `parent` as its parent: otherwise the call fails and names the orphan. A create is one attempt with no request key, by design (FR-122, FR-131) |
| `linkNodes(source, target)` | `{ linkId, created }` | the tool `store_link_nodes` (lead, FR-128). A `relates` link between two items, in either direction. If `source`'s links already show one to `target`, nothing is created and `created` is false; otherwise `link_issues` makes it and `source` is read back, and the read must show the link. `linkId` is the link's id. itsaplan only: a files store refuses it. A failed call can be retried, because the read first finds a link that landed |
| `listNodes({parent, labels})` | `{ nodes, complete }` | the filtered form of `listNodes`. `labels` must all match. Each node carries `labels` |
| `listDocuments({parent, labels})` | `{ documents, complete }` | as `listNodes`, for documents |
| `searchNodes(text)` | `{ ids, partial, complete }` | the search rule below. A node's text is its identifier, title, body and comments |
| `searchNotes(text, {nodeId})` | `{ notes: [{nodeId, id}], partial, complete }` | every word must match one note's body; no fallback, so `partial` is always false |
| `searchDocuments(text)` | `{ ids, partial, complete }` | the search rule below, over a document's title and text |

**The search rule (both adapters; itsaplan is the reference).** Each word of the query must occur, as a
case-insensitive substring, in the item's text. Words are separated by spaces. If some item holds every
word, the result is those items with `partial: false`. If none does, the result is the items that hold
some word, with `partial: true`. An empty result is `partial: true`. Where an item's text cannot be read in
full (itsaplan's comment cursor can stop advancing), the result is `complete: false`, never a silent
miss. Identifiers are part of the text, so `261` finds `PROJ-261`.

`complete` is the honesty flag. `false` means part of the store was not read, and a caller must not
treat a missing item as absent. The validator reports an incomplete ledger as a defect rather than
certifying citations it could not see.

## 3. Invariants every adapter keeps

1. **Notes are append-only.** Nothing in the contract edits or deletes a note.
2. **A partial read says so.** `complete: false` is returned, never a silent truncation.
3. **Document writes are compare-and-set.** A write against a stale version fails.
4. **Ids are opaque.** Tools compare ids as strings; no tool parses an id for meaning.
5. **Order is not relied on** except through `replyTo`. A caller matches by id.
6. **Reads are scoped.** No operation reaches outside the scope it was created with.
7. **Document parents form a tree.** A document's `parent` is a document or null, and no document is its own ancestor. `listDocuments({parent})` returns the children of a document. A study's reports and appendices are children of its map (store rules, "Study organisation", rule 8).

## 4. How the two solutions meet the operations

Each solution's folder has its own README and adapter: `itsaplan/` and `files/`.

| Operation | itsaplan (`itsaplan/`) | files (`files/`) |
|---|---|---|
| `listNodes`, `listDocuments` | `list_issues` with `parentId` and `labelIds`; documents from `GET /projects/{key}/documents` | the index, filtered by parent and labels |
| `readNode`, `readDocument` | `GET /issues/{id}`; `GET /projects/{key}/documents/{id}` | the item's file: `nodes/<id>.md`, `documents/<id>.md` |
| `listNotes` | the feed, `GET /issues/{id}/feed`, cursor-paged; `complete` is false when the cursor stops advancing | `notes/<nodeId>/<id>.md`, in order |
| `appendNote` | MCP `add_comment` | a new `notes/<nodeId>/<id>.md`, created exclusively |
| `createChildNode` | MCP `create_issue` with `parentId`, `columnId` (the column whose `stateType` is `completed`, from `get_project`) and `description`; then MCP `get_issue`, whose `parentId` must be the node (the create reply omits it) | not supported: a files store refuses it |
| `linkNodes` | MCP `get_issue`, whose `links` may already hold a `relates` entry to the target, in either direction (then nothing more is written); otherwise MCP `link_issues` with `kind` `relates` and `targetIssueId`, then `get_issue` again, which must show the link (the link_issues reply omits its details) | not supported: a files store refuses it |
| `writeDocument` | MCP `update_document` with `version` | a rewrite of `documents/<id>.md` after a version check, under the lock |
| `searchNodes`, `searchNotes`, `searchDocuments` | `search_issues` and `list_documents` with `q` give candidates; the rule (section 2) is applied to each candidate's own text | the index: FTS5 trigram, substring matching |

Quirks the itsaplan adapter absorbs, so no tool has to: the issue list's cap above 100 rows is unmeasured; the
feed's cursor does not advance when re-sent; comment bodies are markdown, not HTML.

## 5. Outside the contract

Creating nodes and documents is not a tool operation, except `createChildNode` (section 2), which creates one child item
on itsaplan. Other creation uses the store's own tools (for itsaplan, the runbook's `create_issue` and `create_document`).
The files adapter's own tool is `study-store.ts` (`--init`, `--seed`, and the store's `createNode`, `createDocument`,
`importNote`). Its `index.sqlite`
is derived from the Markdown files and is never edited by hand. Roles, permissions, pins and archiving are
store features the study does not depend on. Labels are the exception: `listNodes` and `listDocuments`
filter by them (section 2).

## 6. Adding a store

1. Implement the seven operations as a new `kind` in `<skills>/store-contract/scripts/study-store.ts`.
2. Keep the invariants in section 3. The `complete` flag is the one most often lost.
3. Run `bun <skills>/store-contract/scripts/study-store.ts --self-test` and `<skills>/evidence-study/scripts/test-files-store.sh` against a fixture
   of the new store. A store that passes the files fixture's three seeded defects is checking, not
   just reading.

## Why it is shaped this way

- **The concepts came from the protocol, not from a product.** Every fact, decision and report rule
  in `SKILL.md` needs one of these concepts; none needs a product feature.
- **The adapter absorbs the product's quirks.** The stuck cursor and markdown bodies
  were each a silent failure (a ledger that read as empty, a re-post of the whole history). They now
  live in one adapter, and the tools see `complete` instead.
- **The files adapter is the proof.** A store that needs no service can be checked in CI, and the
  validator's findings do not depend on which platform hosts the evidence.

## 6. Statuses and the label vocabulary

Items carry one state, and labels from one vocabulary. Both are checked by the factory workflow skills
(`check-boundary.js`), so an item cannot record a state or a label that is not listed here. The lists below
are the source; `scripts/vocabulary.ts` reads the block.

**States.** The item states the workflow skills use. On itsaplan they are the project's columns:

| State | itsaplan column | Meaning |
|---|---|---|
| `backlog` | Backlog | not yet ready to start |
| `todo` | Todo | ready to start |
| `in-progress` | In Progress | a run or a person is working on it |
| `done` | Done | finished; only after a merge, or a done test and its result (run rules, factory-router) |
| `canceled` | Canceled | stopped without finishing |

The decision register's statuses (`proposed`, `accepted`, `superseded`, `open`) are a separate vocabulary,
in the register table of a map document.

**Labels.** Labels are created once per project, by an admin or project lead, before the first run. A label
outside this list is a defect. Names are matched exactly, or by a pattern.

```vocabulary
{
  "states": ["backlog", "todo", "in-progress", "done", "canceled"],
  "labels": {
    "exact": ["volatile", "decision", "spike", "open-question", "risk", "evolve", "evolve-fact", "backlog", "deferred", "fr"],
    "patterns": [
      "^prov:(primary|secondary|inference|unknown)$",
      "^sup:(corroborated|direct|partial|contradicted|absent|unjudgeable)$",
      "^ws:[0-9]+$",
      "^evolve:[a-z0-9-]+$",
      "^study:[a-z0-9-]+$"
    ]
  }
}
```

The `prov:*` and `sup:*` labels are the two grade axes of a fact (see the itsaplan object model, section 5).
`ws:<n>` groups tasks by workstream. `evolve:<skill>` belongs to skill-evolution cycles, and `evolve-fact`
marks their fact items. `study:<name>` is a project's grouping label, and is listed by pattern so each
project's grouping labels need no edit here. `backlog`, `deferred` and `fr` mark a parentless item that is
not a study root (store rules, "Study organisation", rule 5, and the structure checker, FR-017).
