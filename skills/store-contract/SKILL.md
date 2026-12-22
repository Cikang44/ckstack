---
name: store-contract
description: Reference for the project's study store contract and the rules for reading and writing it. Read when a skill reads or writes a study or tracker store (evidence-study, study-review, study-synthesis, ck-ship, ck-deliver, tasks-to-mvp), or when choosing between the itsaplan store and a file store. Reference only; it is not a workflow.
---

# Store contract

The operations and invariants every store implements, and the rules a skill follows when it reads or
writes one. Both are reference files, not steps:

- `references/store-contract.md`: the concepts (node, note, fact, document, register), the seven
  operations and the search and filter operations, the invariants, and what each adapter does.
- `references/store-rules.md`: how to choose a store (the project's tracker, else `.ckstack/`), when to
  read and write, what counts as finished, and the exceptions with their reasons.
- `references/inbox.md`: how a lead routes tasks to workers through the daemon's inbox, how it reads and acks the returns, and the worker's brief.

## The two solutions

Each store solution has its own folder, with its adapter and a README. The contract applies to both; each folder says what is particular to it.

- **`itsaplan/`**: the project's tracker. Choose it when the project has an itsaplan project and the studies or work items should live there. Needs a project key, an origin and a key file. See [itsaplan/README.md](itsaplan/README.md).
- **`files/`**: a folder of Markdown files, with a SQLite index derived from them. Choose it for a project without a tracker, or to keep a study in the repository. Local and single-writer. See [files/README.md](files/README.md).

No solution is a default. The user chooses one per session, with the `store-select` skill.

The implementation is `skills/store-contract/scripts/study-store.ts`. The MCP server over it is
`skills/store-contract/scripts/store-mcp.ts`.
