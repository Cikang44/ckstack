# Change: access field renamed, and specialties added at plan level

Date: 2026-12-17
Approval: **oral**, in chat, by the owner on 2026-12-17. The answers: "Add specialties (Recommended)" and "Rename access to `access` (Recommended)".

**Kind of change.** Wording only for the spec. No requirement changes what must be true.

## MODIFIED Requirements (wording only)

### FR-115 — note and document writes by a declared worker are refused
- **FR-115** Note and document writes to a study store, by a session declaring `access: worker`, are refused, and the result goes to the lead's inbox instead.
  - check: `skills/store-contract/scripts/test-store-worker-refused.sh` (to be written)
  - Scenario: declared worker writes directly
    - Given a session declares `access: worker`, and the shared server does not verify the declaration
    - When the declared worker session appends a note or writes a document to a study store
    - Then the write is refused, and the result is delivered to the lead's inbox instead
  - Scenario: session declares no access
    - Given a session declares no access
    - When the session without an access declaration appends a note to a study store
    - Then the write is accepted, as before (FR-116)

*Was:* the same text with "declaring the worker role" and "declares no role". The meaning is unchanged. The word "role" was renamed to "access" because "role" also named a job (DEC-007).

Wording also changed in DEC-006 and in the Security line of the non-functional requirements. These are records, not requirements, and the lock does not cover them.

## Plan-level (not a requirement)

- **Specialties.** A worker's routing note carries `specialty=<name>`. Each specialty has a brief profile in `skills/conductor/profiles/`. The first profiles are `engineer` and `qa`. A specialty never changes access, so the access table is read by `access` alone.
- The access table, previously called the role table, is unchanged in what it allows.

## Cost

- The lock is refreshed for FR-115. No task is invalidated by wording alone, because FR-115's steps and checks are the same.
- Tasks T-003, T-004, T-007, T-011, T-012 and T-013 were reworded in the plan and tasks, and their tracker sub-issues are synced.
