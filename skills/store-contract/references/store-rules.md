# Store rules: how a skill reads and writes the project's store

Applies to every skill that reads or writes a study or tracker: evidence-study, study-review,
study-synthesis (evidence), and ck-ship, ck-deliver, tasks-to-mvp, conductor (software engineering).
The contract the stores implement is `store-contract.md`, next to this file.

## Choosing the store

1. The project's own tracker, if it has one (on this project, itsaplan, the project's key).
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
  stays until a deferred study decides whether it becomes the rule.

## Study organisation

These rules apply to new study items (APIPE-276, decisions D2 options B and D). Existing items are not
renamed: renaming without a check is churn. `scripts/check-study.js` (FR-017) reports the parts of these
rules it can see.

1. One root per study: a [STUDY] item, with a [CHARTER] child whose body is non-empty or which has a note. A study is either top-level (parentless) or nested inside another study, never inside a node that is not a study (FR-023).
2. The ledger is titled with its study key, as "[LEDGER] <study key> facts", so ledgers of different studies do not share a title.
3. Each study has a map, titled with the study's name (the root title without the [STUDY] tag). A top-level study's map is a child of the study index. A nested study's map is a child of its parent study's map (FR-023). The map title carries no "Study map" prefix, because its place under the index says what it is. The index holds the top-level studies only; `check-study.js` reports anything else under it (FR-022).
4. The study index is generated from the roots and checked, not written by hand. The checker reports a root with no index row, and an index row with no root.
5. Every parentless item is a study root, or carries a backlog, deferred or fr label, or is canceled (its state is `canceled`, section 6 of the contract). A canceled item is finished or dropped work and needs no study home. Every other parentless non-study item is reported.
6. Every study's items carry its study:<slug> label, in addition to the title tags.
7. Two fact models exist. Each study says in its charter which one it uses: ledger comments (the default), or evolve-fact work items (the skill-evolution exception above).
8. Study documents hang off their map. A document titled "Report" or "Appendix" is a child of its study's map, and the map is a child of the study index (rule 3). `check-study.js` reports a Report or Appendix that is not under a map (FR-021).

## Never

- Keep evidence only in local files when the project has a store.
- Use a store other than the project's.
- Count a refused or incomplete write as done.
