# DEC-006 reopened: per-role tokens (2026-12-22)

**Approval.** The direction was approved in chat by the owner on 2026-12-22: "Yes, via spec-evolution", to reopen DEC-006
with per-role tokens, one for the lead and one for the worker. That approval is oral. The requirement text below is
pending the owner's written acceptance. The lock is not re-run until it is accepted.

## MODIFIED Requirements

### FR-109 — the shared server accepts owner-role callers only
- **FR-109** The shared server accepts requests only from the local machine, and only with a token that one of the owner's roles holds.
  - check: `skills/store-contract/scripts/test-server-access.sh` (extended: a token that no role holds, and the worker token on a lead call)
  - Scenario: unauthorised caller
    - Given the shared server is running
    - When a caller connects from another machine, presents no token, or presents a token that no role holds
    - Then the connection is refused, and no store or tracker operation runs

### FR-115 — a worker token cannot write to a study store
- **FR-115** study-ack: Note and document writes to a study store by a call that presents the worker token are refused, and the result goes to the lead's inbox instead. A lead tool called with the worker token is refused, whatever access the call declares.
  - check: `skills/store-contract/scripts/test-store-worker-refused.sh` (extended to the worker token, with and without a declared access)
  - Scenario: worker token writes directly
    - Given a session holds the worker token
    - study-ack: When it appends a note or writes a document to a study store, with or without a declared access
    - Then the write is refused, and the result is delivered to the lead's inbox instead
  - Scenario: lead token, no declared access
    - Given a session holds the lead token and declares no access
    - study-ack: When it appends a note to a study store
    - Then the write is accepted, as before (FR-116)

## ADDED Requirements

### FR-118 — two tokens, one per role
- **FR-118** The daemon issues two tokens, one for the lead role and one for the worker role, each in its own file with mode 600. A call's role is the role of the token it presents. The access a call declares does not decide its role.
  - check: `skills/store-contract/scripts/test-role-tokens.sh` (to be written)
  - Scenario: two roles, one token each
    - Given a daemon starting on an empty home folder
    - When it starts
    - Then it writes a lead token and a worker token, each in a mode 600 file, and a call with the worker token is refused a lead tool whatever access it declares

## REMOVED Requirements

None.

## DEC-006 decided text, updated

- decided: per-role tokens, one for the lead and one for the worker. The token a call presents decides its role, and the
  access a call declares is no longer trusted. Owner's direction on 2026-12-22 (in chat, "Yes, via spec-evolution"). The
  text of FR-109, FR-115 and FR-118 is pending written acceptance (this delta). The cost: each token is a secret to keep,
  and a lost worker token is a rotation.

## Impact assessment

Changed requirements and what depends on them, walked over the declared edges only (`satisfies:` and `step:`):

| Changed | Steps that satisfy it | Tasks on those steps | Action |
|---|---|---|---|
| FR-109 (modified) | S-004 | T-004 | stale; re-plan and re-run its checks |
| FR-115 (modified) | S-010 | T-011 | stale; re-plan and re-run its checks |
| FR-118 (added) | none yet | none | nothing invalidated; new steps needed |

Review, not invalidated: FR-111 and FR-114 are listed as affected by DEC-006. Their text is unchanged. Their identity now
comes from the token, so their checks are re-read at implementation.

Plan prose that states the old model, to be rewritten with the merge: the per-run identity paragraph and the access
paragraph in the plan's overview. These are prose, not steps.

Not touched: FR-108 and DEC-005 (key custody), FR-116 (callers holding the lead token keep the same results).

New steps needed (not yet planned): the daemon issues and checks two tokens; the shim presents the worker token through a
per-project registration; the lead registration keeps the lead token; `test-role-tokens.sh` (to be written).

## Cost

Re-run T-004 and T-011, with their checks extended. The FR-118 work is new.

## Stop point

Re-lock is held until the owner accepts the requirement text in writing. Re-locking before that would erase the evidence
that the requirements changed (spec-evolution, step 7).

## Acceptance and re-plan (2026-12-22)

- **Accepted as written** by the owner on 2026-12-22, in chat, in answer to the acceptance question. Oral, recorded here.
- **Re-planned:** S-004 (FR-109) and S-010 (FR-115) rewritten against the new text; S-015 added for FR-118. T-004, T-011
  re-tasked; T-016 added for S-015.
- **Also changed, outside the declared edges:** S-005 and T-005 (FR-105, unchanged). Their text named the owner token, which
  the shim no longer sends unless the registration names it. Their checks are unchanged. T-005 is marked stale, as an
  over-invalidation: the cost is one re-run.
- **Stale until implemented:** T-004, T-005, T-011.
- **Re-lock:** run after this section, with the accepted text.

## Known limit accepted (2026-12-24)

- **Accepted** by the owner on 2026-12-24, in chat, in answer to the question on this wording. Recorded here, as the
  2026-12-22 acceptance is:
  > FR-115 binds only a session that presents the worker token. No worker is registered with that token yet, and a
  > worker with shell access can read both token files, since they belong to the same user. Until both are closed, a
  > worker's keeping to the no-lead-calls rule is by convention (the task-worker skill), not enforced by the daemon.
- **Where it sits:** the Security bullet in `spec.md`. No requirement statement or check line changed, so the lock
  digests (which cover requirement statements, check lines and dispositions) are not affected by this section.
- **Correction:** the DEC-006 `decided:` line in `spec.md` said "accepted ... in writing". The acceptance above is oral, in
  chat, so the line now says that.
- **Task-worker skill:** the Access section now tells a worker not to read the token files under the daemon's home.
- **Re-lock:** not needed for this text. The lock was refreshed in 79db9c9 (2026-12-22, `--accept-change`), and the
  Security bullet is not one of the lock's covered fields.
