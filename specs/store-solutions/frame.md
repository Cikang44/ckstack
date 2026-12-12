# FR-016 — store-contract separates its two store solutions, in code and in docs

Requirement id: FR-016
Problem: store-contract mixes its two solutions. The itsaplan adapter and the folder adapter (Markdown with a SQLite index) share one 940-line file, and the docs describe the folder store only in passing. A reader cannot tell which rule or file belongs to which solution, or what choosing each one means.
Non-goals: no change to the contract's operations, search rules, states or labels; no change to what either store stores or returns; no change to the file layout on disk; no change to the MCP tool names or arguments.
Success measure: store-contract has `itsaplan/` and `files/` folders, each with its adapter and a README stating its layout, limits and when to choose it; scripts/study-store.js is a facade under 250 lines (it keeps the self-test and command line) that re-exports the same API; every conformance, self-test and boundary oracle passes unchanged; no document still describes the retired nodes.json or documents/*.json layout.
Blast radius: Tier 2: the adapter used by the validators, the MCP server and the boundary checker, and the contract docs. No payment, auth or migration path, and no change to stored data. A human decides.
Tier confirmed by: jingglang, tier 2
