# Frame: session inbox and shared store daemon

Requirement id: FR-118
Problem: Sessions that share a study write to its store with no coordination, so two writes at once can report a failed write that actually landed, and a second session can fail to open the store. A lead session also has no durable way to receive a worker's result.
Non-goals: a server reachable from another machine; the agent loop, in which a lead re-dispatches workers unaided; reuse of the reference project's code.
Success measure: writes whose reported result matches the store, over all writes made while two or more sessions share one store; passable at 100% (baseline 79 of 82 in the stress probe).
Blast radius: the tracker key and who may connect (an auth path), and bulk writes to every study store, so tier 3.
Tier rule: auth path -> tier 3
Tier confirmed by: auto-deliver (rule auth path), tier 3

Source: `specs/session-inbox/prd.md` (decided 2026-12-17) and `specs/session-inbox/spec.md` (locked). The requirement id is FR-118, not FR-105: FR-105 to FR-117 are already in the locked spec.
