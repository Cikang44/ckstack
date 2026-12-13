# Frame: FR-025, a node carries its initiative

Requirement id: FR-025

Problem: an initiative groups related delivery items (the pilot, initiative 1, groups FR-017 to FR-020). The store contract has no way to read which initiative an item belongs to, so the checker and the index cannot see it.

Non-goals: no change to the checker's rules (rule 5 waits for the pilot's progress report), no change to build-index.js, no re-parenting of items, no push, no change to ck-ship or ck-deliver workflow text.

Success measure: study-store.js --self-test passes with a check that a node created with an initiative reads back with that initiative, and reads back null when unset, on the files store; the itsaplan adapter fills the field from the issue's initiative and the contract documents it.

Blast radius: tier 2. It changes the shared store contract and both adapters (files, itsaplan). No workflow skill changes behaviour.

Tier confirmed by: jingglang (answered Tier 2 in the question asked in this session; the agent wrote this line from that answer, and the human to confirm it)
