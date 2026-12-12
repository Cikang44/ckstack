# Store rules: how a skill reads and writes the project's store

Applies to every skill that reads or writes a study or tracker: evidence-study, study-review,
study-synthesis (evidence), and ck-ship, ck-deliver, tasks-to-mvp, conductor (software engineering).
The contract the stores implement is `skills/evidence-study/references/store-contract.md`.

## Choosing the store

1. The project's own tracker, if it has one (on this project, itsaplan, project key APIPE).
2. Otherwise a file store at `.ckstack/` in the project root. This is the default folder for a file store.
3. A different folder only when the user names it. A missing store is created on the user's word, never
   silently (`openStore` asks, or fails with the options when there is no terminal).

No skill assumes a store. It reads the project's choice, then uses it.

## Reading

- Read the store before judging, and before any claim about what a study or item says. Do not answer
  from memory of an earlier read.
- A read that is incomplete says so (`complete: false`). Do not treat a missing item as absent.

## Writing

- Write findings as they are made, before the next step. A context that ends with unwritten findings
  loses them.
- A write is finished only when the store returns its identifier (a note id, a version). A stale
  document version is refused, and a refusal is not a success.
- Notes are append-only. A correction is a new note that replies to the one it corrects. Nothing is
  edited in place.
- Creating nodes and documents goes through the store's own tools, not by hand-editing its files.

## Store objects

| Concept | Meaning |
|---|---|
| node | an item: a study root, charter, ledger, decision, task, work item |
| note | an append-only remark on a node; a fact is a note |
| document | versioned text: a map, a report, a proposal, a frozen test set |
| register | the decision table in a map document; a status changes by a new row |

## Exceptions, with reasons

- **skill-evolution stores facts as work items**, not notes, so the facts can be filtered by label
  (`evolve-fact`). MCP can read and text-search notes but cannot filter them by label. The exception
  stays until the store-integration study (APIPE-243) decides whether it becomes the rule.

## Never

- Keep evidence only in local files when the project has a store.
- Use a store other than the project's.
- Count a refused or incomplete write as done.
