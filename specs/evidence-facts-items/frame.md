# Frame: facts as ledger items

Requirement id: FR-119

Problem: a fact posted by evidence-study is a comment on the ledger, so it cannot link to the node it cites in itsaplan; itsaplan links issues to issues and documents to issues, and no route links a comment to an item (APIPE-530 ledger, F1 to F4). The owner decided on 2026-12-18 that each fact becomes a child item of the ledger, linked to the nodes it cites (D1 option c, D2 option d), and the validator already reads such items, but nothing writes them yet.

Non-goals: no change to how itsaplan renders links (spike APIPE-537 checks that by hand); no migration of fact comments F1 to F15; no supersession of fact items yet; no change to the auto-deliver skill or its gates.

Success measure: the study writer creates each fact as a child item of the ledger, linked to each cited issue, and a second run creates nothing, proven by a new writer test and by a live rerun on ledger APIPE-530 that reports zero new items.

Blast radius: adds a store operation that creates items and links in the tracker through the store daemon, one item per fact, which is bulk writes to a store; changes the daemon tool table, whose callers are study-store, the inbox and the validator; touches evidence-study scripts and docs. Tier rule: bulk writes to a store -> tier 3.

Tier confirmed by: auto-deliver (rule bulk writes to a store), tier 3
