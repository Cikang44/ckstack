# Change note: routing lives in the store

Date: 2026-12-17
Status: noted. `plan.md` is not yet edited, and `tasks.md` is not yet updated.
Spec impact: none. FR-114 names no storage, so this is a plan change.

**Principle (owner, in chat).** The study store is the source of truth. The inbox is only a messaging layer: it
carries messages between sessions, and nothing in it is the record.

**Decision.** A routed task is recorded in the store, not in a folder under the daemon's home.

**What changes in `plan.md` when it is applied**

- Data shape: remove `tasks/<workerId>/<taskId>.md`.
- Routing: the lead appends a note to the task's existing `[Tn.m]` node, in the form `routed: worker=<workerId> lead=<leadId>`. Which routing note counts when there are several is not yet decided (see the defects review).
- `inbox_route` becomes a note append. `inbox_tasks` lists the task nodes that carry a routing note naming the caller. FR-114 is unchanged.
- Returns stay in the inbox, because FR-115 stops workers writing notes to a study store. The lead records each return in the store, and only then acknowledges it.
- The Not-doing line "changing what any store holds" needs narrowing for routing notes. They are ordinary notes, not a new format.
- Task ids must allow dots (`T1.1`). The current name pattern `[A-Za-z0-9_-]` rejects them.

**Affected steps and tasks:** S-007 (route), S-008 (`inbox_tasks`), S-009 (ack after the store write), S-012 (routing call); tasks T-007, T-009 and T-013.

**Open before applying:** the store's notes carry no author field, so a routing note cannot show who wrote it. See the defects review.
