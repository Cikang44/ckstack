# Spec: a shared store server and a session inbox

**Retired** on 2026-12-27 by `specs/delivery-orchestrator/spec.md`. Kept as a record; none of it is current.

Source: `specs/session-inbox/prd.md`, decided 2026-12-17. Intent lives in the PRD; this file holds only what must be true. Design belongs in plan.md.

## Requirements

- **FR-105** study-ack: A write from a session sharing one study's store reports a result matching the store.
  - check: `scripts/test-store-concurrency.sh` (to be written; two sessions, forty appends each, plus one document write each)
  - Scenario: two sessions write at once
    - study-ack: Given two sessions share one study store
    - When each appends forty notes and both write the same document at the same time
    - Then every write reported as applied is in the store, no write reported as failed is in the store, and the document holds one of the two texts at one version

- **FR-106** study-ack: A session can open a study store while another session writes to the same store.
  - check: `scripts/test-store-open-under-write.sh` (to be written)
  - Scenario: second session opens during a write
    - study-ack: Given one session is appending notes to a study store
    - When a second session opens the same store
    - Then the second session opens it and reads every note the first has reported as applied

- **FR-107** A write arriving while another write to the same store is in progress waits for the first to finish, and is not refused.
  - check: `scripts/test-store-writer-queue.sh` (to be written)
  - Scenario: second writer during a write
    - study-ack: Given session A is in the middle of a write to a study store
    - When session B writes to the same store
    - Then B's write completes after A's with no error, and both writes are in the store

- **FR-108** Only the shared server's code reads the tracker key, and no session is given the key or its value.
  - check: `skills/store-contract/scripts/test-key-custody.sh` (to be written; lists every program that opens the key file, and runs one tracker call with a sentinel key value)
  - Scenario: key read outside the server
    - Given the shared server is running with the tracker key in its config
    - When each program in the repository that reaches the tracker runs one call, and the test lists every program that opens the key file
    - Then only the shared server opens it, and the sentinel key value appears in no argument, environment variable or output of any other program

- **FR-109** The shared server accepts requests only from the local machine, and only with a token issued to a role of the owner.
  - check: `skills/store-contract/scripts/test-server-access.sh` (extended: a token issued to no role, and the worker token on a lead call)
  - Scenario: unauthorised caller
    - Given the shared server is running
    - When a caller connects from another machine, presents no token, or presents a token issued to no role
    - Then the connection is refused, and no store or tracker operation runs

- **FR-110** A write reported as failed is absent from a files store afterwards, and a retried tracker write lands once.
  - check: `skills/store-contract/scripts/test-store-failed-write.sh` (to be written; makes a files write fail after it has started, and makes a tracker write land and then report failure)
  - Scenario: failed write to a files store
    - Given a write to a files store fails and its caller is told so
    - When the store is read afterwards
    - Then the write is absent, so the caller can retry it without creating a duplicate
  - Scenario: tracker write that landed but reported failure
    - Given a tracker write landed, and its reply was lost so the caller reports failure
    - When the caller retries the same write
    - Then the tracker holds one note for it

- **FR-111** A worker's return stays in the lead's inbox after the worker's session ends.
  - check: `scripts/test-inbox-return.sh` (to be written)
  - Scenario: worker session ends
    - Given a worker finishes its task and its session closes
    - When the lead reads its inbox
    - Then the return is present, with the worker's identity and the task it answers

- **FR-112** A return not yet read by the lead survives a restart of the lead or of the shared server.
  - check: `scripts/test-inbox-restart.sh` (to be written; restarts the lead and then the server before the read)
  - Scenario: restart before reading
    - Given a return is in the inbox and has not been read
    - When the lead or the shared server restarts
    - Then the lead reads the return after the restart, and it is not lost

- **FR-113** A return delivered more than once with the same text is recorded once and marked as a repeat, and a return with different text for the same task and state is recorded as a reply to the first.
  - check: `skills/store-contract/scripts/test-inbox-repeat.sh` (to be written)
  - Scenario: return delivered twice
    - Given the same return is delivered twice
    - When the lead records its returns
    - Then the store holds one record for that task state, and the second delivery is marked as a repeat
  - Scenario: correction for the same task and state
    - Given a return for a task and state is recorded
    - When a second return for the same task and state carries different text
    - Then the store holds the second text as a reply to the first, and neither text is lost

- **FR-114** A lead routes each task to a named worker and waits for the return.
  - check: `scripts/test-inbox-route.sh` (to be written)
  - Scenario: lead with two workers
    - Given a lead has two named workers
    - When it sends one task to each
    - Then each worker receives only its own task, and the lead's wait ends when both returns are in its inbox

- **FR-115** study-ack: Note and document writes to a study store by a call presenting the worker token are refused, and the refused write is delivered to the lead's inbox instead. A lead tool called with the worker token is refused, whatever access the call declares.
  - check: `skills/store-contract/scripts/test-store-worker-refused.sh` (extended to the worker token, with and without a declared access)
  - Scenario: worker token writes directly
    - Given a session holds the worker token
    - study-ack: When the session appends a note or writes a document to a study store, with or without a declared access
    - Then the write is refused, and the result is delivered to the lead's inbox instead
  - Scenario: lead token, no declared access
    - Given a session holds the lead token and declares no access
    - study-ack: When the session appends a note to a study store
    - Then the write is accepted, as before (FR-116)

- **FR-116** study-ack: Existing callers of the study store get the same results as before the change.
  - check: `skills/store-contract/scripts/study-store.ts --self-test` study-ack: a file name, not a study
  - Scenario: existing caller
    - study-ack: Given a caller that reads and writes the study store through the existing operations
    - When the same calls run after the change
    - Then every result matches the result before the change

- **FR-117** A lead can cancel a routed task, reassign a routed task to another worker, and set a due date on a routed task; a wait reports the task as overdue once the due date has passed.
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

## Non-functional requirements

- **FR-118** The daemon issues two tokens, one for the lead role and one for the worker role, each in a file of mode 600. A call's role is the role of the token the call presents. The access a call declares does not decide its role.
  - check: `skills/store-contract/scripts/test-role-tokens.sh` (to be written)
  - Scenario: two roles, one token each
    - Given a daemon starting on an empty home folder
    - When it starts
    - Then it writes a lead token and a worker token, each in a mode 600 file, and a call that presents the worker token is refused a lead tool whatever access the call declares

- **Reliability:** FR-105, FR-106, FR-110 and FR-112 cover concurrent writes, reads during writes, failed writes and restarts.
- **Security:** FR-108 covers which code reads the key, and FR-109 who may connect. FR-115 depends on the token a session presents (DEC-006, FR-118). Known limit, accepted by the owner on 2026-12-24: FR-115 binds only a session that presents the worker token. No worker is registered with that token yet, and a worker with shell access can read both token files, since they belong to the same user. Until both are closed, a worker's keeping to the no-lead-calls rule is by convention (the task-worker skill), not enforced by the daemon.
- **Maintainability:** FR-116 keeps existing callers unchanged.
- **Performance efficiency:** not applicable yet. Measure 2 in the PRD has no band until a baseline run exists.

## Open decisions

- **DEC-001** Who holds the tracker key?
  - options: each session holds its own, as today; only the shared server holds it; a separate process per study holds it
  - owner: owner (jingglang)
  - affects: FR-108, FR-109
  - disposition: human
  - decided: only the shared server holds it. Accepted by the owner on 2026-12-17, at the recommendation: one place to pace requests against the key's rate limit, and one place to revoke it. The cost is one more process that must be running.

- **DEC-002** May a result be delivered twice after a crash?
  - options: yes, when the lead can recognise the repeat; no, a failed delivery is shown to the lead; yes, and the lead is not told
  - owner: owner (jingglang)
  - affects: FR-112, FR-113
  - disposition: human
  - decided: yes, when the lead can recognise the repeat. Accepted by the owner on 2026-12-17, at the recommendation. The cost is a recognition step on the lead's side.

- **DEC-003** One PRD or two?
  - options: one PRD, with the shared server shipping first; two PRDs, each with its own owner
  - owner: owner (jingglang)
  - affects: FR-105, FR-106, FR-107, FR-108, FR-109, FR-110, FR-111, FR-112, FR-113, FR-114, FR-115, FR-116
  - disposition: human
  - decided: one PRD, with the shared server shipping first. Accepted by the owner on 2026-12-17, at the recommendation.

- **DEC-004** Is the reference project's mailbox design checked before the inbox is built?
  - options: build from its README and design notes; study its mailbox code and transactions; prototype, then measure against FR-112 and FR-113
  - owner: owner (jingglang)
  - affects: FR-111, FR-113, FR-114
  - disposition: study
  - study: APIPE-501
  - cost: about 30 lead tool calls (estimate); the run used about 30 lead calls and 38 worker calls
  - decided: study its mailbox code and transactions. Accepted by the owner on 2026-12-17, at the recommendation. Study APIPE-501 is recorded and passes the run validator. Its findings: the local queue is durable by construction, one SQLite transaction per change and reload in queue order (F1.3, F1.5), but no crash test exists; the return path is not settled, because the platform send path and any retry were outside the files read (F2.8). Non-blocking.

- **DEC-005** Who may read the tracker key on this machine?
  - options: the shared server runs as a separate user (not built); the same user, with only the shared server's code reading the key; the same user, with FR-108 kept as a process-list check
  - owner: owner (jingglang)
  - affects: FR-108
  - disposition: human
  - decided: the same user, with only the shared server's code reading the key. Accepted by the owner on 2026-12-17 in chat ("Key Custody: Running as same user"); see changes/2026-12-17-declared-identity-key-custody.md. The cost: a same-user process can still read the key file, so FR-108 no longer rules that out.

- **DEC-006** How does the shared server learn which session is calling?
  - options: a per-session token delivered through the environment (not available: T3 starts a run with no per-run environment); an access and a name declared on each call, recorded and not verified; a separate token per access issued by the launcher (not available for the same reason)
  - owner: owner (jingglang)
  - affects: FR-111, FR-114, FR-115
  - disposition: human
  - decided: per-role tokens, one for the lead and one for the worker. The token a call presents decides its role, and the access a call declares is no longer trusted. Owner's direction on 2026-12-22 (in chat, "Yes, via spec-evolution"). The owner accepted the text of FR-109, FR-115 and FR-118 in chat on 2026-12-22, orally (changes/2026-12-22-per-role-tokens.md). The cost: each token is a secret to keep, and a lost worker token is a rotation.

- **DEC-007** Which identity is recorded as the author of a tracker write?
  - options: the owner's key for every write; the declared name in the note body; an itsaplan agent per declared name, for leads and workers
  - owner: owner (jingglang)
  - affects: FR-111, FR-114
  - disposition: human
  - decided: an itsaplan agent per declared name, for leads and workers. Accepted by the owner on 2026-12-17 in chat (author per worker, then an agent per lead as well); see changes/2026-12-17-author-retries-corrections-controls.md. The cost: one agent and key per name, and the tracker's actor is only as trustworthy as the daemon's choice of key from the declared name (DEC-006).

- **DEC-008** Are retried tracker writes deduplicated?
  - options: extend FR-110 to tracker writes; keep FR-110 to files stores only; accept duplicates and collapse them on read
  - owner: owner (jingglang)
  - affects: FR-110
  - disposition: human
  - decided: extend FR-110 to tracker writes, so a retried write lands once. Accepted by the owner on 2026-12-17 in chat. The cost: a request key in every tracker note, and a lookup before each retry.

- **DEC-009** How is a corrected return with the same task state handled?
  - options: first wins; key on content, with a different text stored as a reply; store both as notes
  - owner: owner (jingglang)
  - affects: FR-113
  - disposition: human
  - decided: key on content, with a different text stored as a reply to the first. Accepted by the owner on 2026-12-17 in chat. The cost: the lead reads a reply as a correction.

- **DEC-010** Should the lead control routed tasks?
  - options: add cancel, reassign and due dates as a requirement; leave control to the tracker; defer
  - owner: owner (jingglang)
  - affects: FR-117, FR-114
  - disposition: human
  - decided: add the requirement. Accepted by the owner on 2026-12-17 in chat. The cost: a new step and its tests.
