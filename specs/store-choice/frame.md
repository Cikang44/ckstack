# FR-015 — Store adapters belong to the store contract, and every session names its store

Requirement id: FR-015
Problem: The itsaplan adapter, its object model and its traps are in evidence-study, although the contract is shared by every workflow skill. The tools default to itsaplan without saying so, so a user cannot tell which store a run wrote to, and the MCP server's store is fixed when it is registered, so it cannot differ by session.
Non-goals: no change to what either adapter stores or returns; no change to the seven operations or the search rules; no change to the parity results; no new store kinds; no change to the store's files layout.
Success measure: The itsaplan adapter and its references live under the store-contract skill; no tool or MCP call has a default store; a `store-select` skill asks the user once per session and the tools refuse to run without its choice; every run prints the store kind and location it used; an MCP call with a `store` argument reads and writes that store; the conformance suite passes on both stores.
Blast radius: Tier 2: moves the adapter used by the validators and the MCP server, changes every tool's entry point and the MCP call shape. No payment, auth or migration path. The MCP server reaches the tracker with a key, so the key is read from a file named per call, never printed.
Tier confirmed by: jingglang, tier 2
