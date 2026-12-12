# FR-012 — Boundary checks for conductor and ck-deliver

Requirement id: FR-012
Problem: The store-contract checker covers ck-ship, tasks-to-mvp and skill-evolution. conductor writes tracker comments and states with no checkable rule, and its Done rule (C11) is prose outside merges. ck-deliver's state is files in specs/<feature>/, checked only by intake.py and drive.py, not by a boundary check.
Non-goals: no change to conductor's runtime or to the itsaplan adapter; no new store objects; no change to ck-deliver's merge rules (the agent merges locally, a human decides the default branch).
Success measure: On the files store, the conductor check fails a comment without its [role][run][seq] head and a Done item with no merge or done-test comment, and passes the complete cases; the ck-deliver check fails a frame without a confirmed tier and attempts beyond the budget of 3, and passes the complete case.
Blast radius: Tier 2 proposed: the shared boundary checker used by two more skills, and no payment, auth or migration path. A human decides.
Tier confirmed by: jingglang, tier 2
