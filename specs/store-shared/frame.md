# FR-011 — Shared study store for evidence and software-engineering skills

Requirement id: FR-011
Problem: The store contract lives inside evidence-study, but skills that produce evidence (study-review, skill-evolution, ck-ship, ck-deliver, tasks-to-mvp, conductor) read and write trackers ad hoc, with no enforced rule. The file store has no default folder.
Non-goals: no change to the itsaplan server; no multi-writer support; no migration of existing file stores; no change to conductor's runtime behaviour beyond calling the shared store.
Success measure: A seeded defect (a study-review run that finishes without its `[REVIEW]` note, a skill-evolution cycle with no fact items) is caught by a boundary check on both itsaplan and the files store, and the conformance suite passes on both.
Blast radius: Tier 2 proposed: shared store module and validators used by evidence-study and software-engineering skills, a default file-store folder (`.ckstack/`), and a new MCP surface for the store. The MCP server holds write access to the tracker; if that makes it auth-adjacent, the tier is 3. A human decides.
Tier confirmed by: jingglang, tier 2
