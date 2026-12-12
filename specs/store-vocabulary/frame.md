# FR-013 — Statuses and label vocabulary in the store contract, enforced by the factory workflow skills

Requirement id: FR-013
Problem: The store contract has labels only as a filter and has no statuses. The label vocabulary lives in the itsaplan object model and has already drifted (the APIPE project has labels the model does not list, and evolve labels were created outside it). The factory workflow skills (ck-ship, ck-deliver, tasks-to-mvp, conductor, factory-router) write states and labels with no shared list to check against.
Non-goals: no change to the itsaplan server or its project setup; no renaming or deleting existing labels; no change to conductor's runtime; no change to the register statuses already in the contract.
Success measure: A check fails a seeded item that uses a label or a state outside the contract's vocabulary, and passes the complete vocabulary case; each of the five factory workflow skills names the vocabulary in its Store section.
Blast radius: Tier 2 proposed: the shared contract and checker, and five workflow skills. No payment, auth or migration path. A human decides.
Tier confirmed by: jingglang, tier 2
