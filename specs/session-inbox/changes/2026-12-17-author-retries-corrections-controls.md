# Change: an agent per declared name, retries, corrections and controls

Date: 2026-12-17
Approval: **oral**, in chat, by the owner on 2026-12-17, as answers to five questions with options. Answers: author per
worker, then an agent per lead as well (DEC-007); extend FR-110 to tracker writes (DEC-008); key corrections on content
(DEC-009); add a requirement for cancel, reassign and due dates (DEC-010); run the daemon as a systemd user service
(plan only, S-014).
Status: merged into `spec.md`. Not locked. `spec.lock` still holds the old text, so `chain.py trace` will flag FR-110 and
FR-113 until the owner accepts the new text and the spec is re-locked.

## MODIFIED Requirements

### FR-110 — a failed write is absent from a files store; a retried tracker write lands once
- **FR-110** A write reported as failed is absent from a files store afterwards, and a retried tracker write lands once.
  - check: `skills/store-contract/scripts/test-store-failed-write.sh` (to be written; makes a files write fail after it
    has started, and makes a tracker write land and then report failure)
  - Scenario: failed write to a files store
    - Given a write to a files store fails and its caller is told so
    - When the store is read afterwards
    - Then the write is absent, so the caller can retry it without creating a duplicate
  - Scenario: tracker write that landed but reported failure
    - Given a tracker write landed, and its reply was lost so the caller reports failure
    - When the caller retries the same write
    - Then the tracker holds one note for it

*Was:* "A write reported as failed is absent from the store afterwards," checked by `scripts/test-store-failed-write.sh`.
That cannot hold for a tracker. A lost reply can leave the note in place, and the caller does not know the note's id, so
it cannot delete the note. The absence guarantee is therefore limited to files stores, and the tracker's guarantee is
that a retry lands once.

### FR-113 — identical returns are recorded once; a correction is kept
- **FR-113** A return delivered more than once with the same text is recorded once and marked as a repeat, and a return
  with different text for the same task and state is recorded as a reply to the first.
  - check: `skills/store-contract/scripts/test-inbox-repeat.sh` (to be written)
  - Scenario: return delivered twice
    - Given the same return is delivered twice
    - When the lead records its returns
    - Then the store holds one record for that task state, and the second delivery is marked as a repeat
  - Scenario: correction for the same task and state
    - Given a return for a task and state is recorded
    - When a second return for the same task and state carries different text
    - Then the store holds the second text as a reply to the first, and neither text is lost

*Was:* "A return delivered more than once is recorded once, and the repeat is marked as a repeat," whatever its text. A
corrected return with the same state was dropped, and its text never reached the store.

## ADDED Requirements

### FR-117 — a lead can cancel, reassign and set due dates on routed tasks
- **FR-117** A lead can cancel a routed task, reassign a routed task to another worker, and set a due date on a routed
  task; a wait reports the task as overdue once the due date has passed.
  - check: `skills/store-contract/scripts/test-inbox-controls.sh` (to be written)
  - Scenario: reassign
    - Given a task routed to one worker, with no return yet
    - When the owning lead routes the same task to another worker
    - Then the second worker lists the task, and a return from the first worker is refused
  - Scenario: cancel
    - Given a routed task with no return yet
    - When the lead cancels it
    - Then the task is listed to no worker, and a later return for it is refused
  - Scenario: due date passes
    - Given a routed task with a due date that has passed and no return
    - When the lead waits for its returns
    - Then the wait reports the task as overdue

## REMOVED Requirements

None.

## Decisions recorded (in `spec.md`)

- **DEC-007**: every declared name, lead and worker, writes to the tracker as its own itsaplan agent, and the daemon
  holds each agent's key. Affects FR-111 and FR-114. The cost is one agent and key per name, and the tracker's actor is
  only as trustworthy as the daemon's choice of key from the declared name (DEC-006).
- **DEC-008**: FR-110 extends to tracker writes (the modified FR-110).
- **DEC-009**: corrections are keyed on content (the modified FR-113).
- **DEC-010**: cancel, reassign and due dates are a requirement (the added FR-117).
- Supervision as a systemd user service is a plan decision (S-014), not a requirement.

## Invalidation (walked over the declared edges)

| Changed | Steps (`satisfies:`) | Tasks (`step:`) |
|---|---|---|
| FR-110 | S-002 | T-002 |
| FR-113 | S-007 | T-007, T-008 |
| FR-117 (new) | S-013 (new) | T-014 (new) |

Plan-level changes that touch tasks without a spec change: S-006 (agent keys) makes T-006 stale, and S-014 (new) adds
T-015.

## Cost

- Three existing tasks re-run (T-002, T-007, T-008), and T-006 is re-derived. Their tracker issues are marked stale with
  a comment, and nothing is deleted.
- Two new tasks (T-014, T-015). `tasks.md` is regenerated from the plan after acceptance.

## Does not touch

FR-105, FR-106, FR-107, FR-108, FR-109, FR-111, FR-112, FR-114, FR-115 and FR-116, and the steps and tasks that claim
only those.
