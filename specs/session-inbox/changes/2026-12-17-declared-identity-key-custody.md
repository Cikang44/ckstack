# Change: key custody is code-level, and the worker role is declared

Date: 2026-12-17
Spec: `specs/session-inbox/spec.md`. No `spec.lock` existed; the spec was awaiting the owner's read.
Approval: **oral**, in chat, by the owner on 2026-12-17. The three answers were "Key Custody: Running as same user",
"T3 per-run: No extra mechanism", and "Itsaplan MCP Registration: route through daemon". No review recorded them.

**Reason.** The plan could not meet FR-108 as written: a same-user process can read the key file, so "read by no
session" cannot be checked. It could not meet FR-115 as written: no mechanism gives a session its own identity, because
T3 starts a run with no per-run environment. The owner accepted both limits. The requirements now say what the plan
delivers.

**Not changed: the PRD.** Invariant 1 ("workers hand results to the inbox; the lead records them") now depends on
declared roles, which the owner accepted here. This is a limit on a guarantee, not a new capability, so the PRD's
non-goals are not touched and the PRD is not edited.

## MODIFIED Requirements

### FR-108 — only the shared server's code reads the key
- **FR-108** Only the shared server's code reads the tracker key, and no session is given the key or its value.
  - check: `skills/store-contract/scripts/test-key-custody.sh` (to be written; lists every program that opens the key
    file, and runs one tracker call with a sentinel key value)
  - Scenario: key read outside the server
    - Given the shared server is running with the tracker key in its config
    - When each program in the repository that reaches the tracker runs one call, and the test lists every program
      that opens the key file
    - Then only the shared server opens it, and the sentinel key value appears in no argument, environment variable
      or output of any other program

*Was:* "read by the shared server only, and by no session"; checked by the owner from the process list. The old check
cannot fail under same-user custody, so it is replaced by a machine check.

### FR-115 — note and document writes by a declared worker are refused
- **FR-115** Note and document writes to a study store, by a session declaring the worker role, are refused, and the
  result goes to the lead's inbox instead.
  - check: `skills/store-contract/scripts/test-store-worker-refused.sh` (to be written)
  - Scenario: declared worker writes directly
    - Given a session declares the worker role, and the shared server does not verify the declaration
    - When the declared worker session appends a note or writes a document to a study store
    - Then the write is refused, and the result is delivered to the lead's inbox instead
  - Scenario: session declares no role
    - Given a session declares no role
    - When the session without a role appends a note to a study store
    - Then the write is accepted, as before (FR-116)

*Was:* "A worker session cannot write a note to a study store; its result goes to the lead's inbox instead," with
check `scripts/test-store-worker-refused.sh`. Two changes in meaning: documents are now named, which the old wording did
not cover (a widening); and the role is the one the session declares, not an identity the server verifies (the limit).
The plan's role table (S-010) covers every write tool, including the itsaplan write tools, so the requirement's
"note or document" is the spec's wording and the plan's coverage is wider. The check path now matches the plan.

## ADDED Requirements

None.

## REMOVED Requirements

None.

## Decisions recorded (in `spec.md`)

- **DEC-005**: the key is read by the same user, with only the shared server's code reading it. Changes FR-108.
- **DEC-006**: a session's role and name are declared on each call and recorded, not verified; no per-run mechanism
  is built. Changes FR-115, and affects FR-111 and FR-114.

## Invalidation (walked over the declared edges)

| Changed | Steps (`satisfies:`) | Tasks (`step:`) | Tracker |
|---|---|---|---|
| FR-108 | S-006 | T-006 | APIPE-516 (stale) |
| FR-115 | S-010 | T-011 | APIPE-521 (stale) |

Not invalidated: FR-105 to FR-107, FR-109 to FR-114 and FR-116, and every step and task that claims only them.

**A gap in the declared edges.** S-011 and S-012 tell workers to declare their role, but they claim FR-111 and FR-114,
not FR-115, so the walk does not reach them. The rule is to declare the dependency, not infer it, so they are not
invalidated here. If FR-115 changes again, review them by hand.

## Cost

- Two tasks re-run (T-006, T-011). Their tracker issues are marked stale with a comment. Nothing is deleted.
- Nothing is built against either task, so no work is lost.
- The plan revisions made in earlier turns (S-004 to S-012) are not spec changes. They make the other tasks stale
  through the plan, and tasks.md is regenerated from the plan rather than patched.

## Does not touch

The PRD; FR-105 to FR-107, FR-109 to FR-114 and FR-116; and every step and task that claims only those requirements.
