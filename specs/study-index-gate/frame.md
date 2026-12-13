# Frame: FR-020, the Study index is generated from the study roots

Requirement id: FR-020

Problem: the APIPE Study index (doc 7) is written by hand. It has no row for five study roots (APIPE-272,
259, 119, 102, 75), it has a row for APIPE-23, which is not a root, and nothing stops the drift. The structure
checker (FR-017) reports the drift but nothing runs it on the index.

Non-goals: no re-parenting, no renaming of existing items, no label changes, no change to the checker's rules,
no push, no change to ck-ship or evidence-study in this slice.

Success measure: build-index.js rewrites only the marked block of the index from the study roots, and a
files-store fixture shows that the regenerated index passes the checker's index checks (no missing row, no row
that names a non-root).

Blast radius: tier 2. It changes the shared tracker index (APIPE doc 7) and adds one store script. It touches no
workflow skill.

Tier confirmed by: jingglang (answered Tier 2 in the ck-deliver question; the agent wrote this line from that answer, and the human to confirm it)
