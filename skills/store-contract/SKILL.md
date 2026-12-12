---
name: store-contract
description: Reference for the project's study store contract and the rules for reading and writing it. Read when a skill reads or writes a study or tracker store (evidence-study, study-review, study-synthesis, ck-ship, ck-deliver, tasks-to-mvp, conductor), or when choosing between the itsaplan store and a file store. Reference only; it is not a workflow.
---

# Store contract

The operations and invariants every store implements, and the rules a skill follows when it reads or
writes one. Both are reference files, not steps:

- `references/store-contract.md`: the concepts (node, note, fact, document, register), the seven
  operations and the search and filter operations, the invariants, and what each adapter does.
- `references/store-rules.md`: how to choose a store (the project's tracker, else `.ckstack/`), when to
  read and write, what counts as finished, and the exceptions with their reasons.

The implementation is `skills/store-contract/scripts/study-store.js`. The MCP server over it is
`skills/store-contract/scripts/store-mcp.js`.
