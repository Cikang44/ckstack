# Spec: two delivery skills over an orchestrator contract, with no store daemon

Status: **accepted** by the repository owner on 2026-12-27 (in chat). Tier 3 (it changes who reads the tracker key).

Replaces `specs/session-inbox/`, which this retires: more than half of its requirements go, so this
is a new spec and not a delta. FR-105, FR-106, FR-107 and FR-110 carry over under their own ids.

Decided by the repository owner on 2026-12-27: `deliver-roles` and `deliver-subagent` replace `ck-deliver`, `task-lead`
and `task-worker`; the store daemon is removed entirely.

## Open decisions

- **DEC-001** How long does a role agent live in `deliver-roles`?
  - disposition: human
  - owner: repository owner
  - options: one per role for the whole run; one per role for each slice
  - recommend: one per role for the whole run
  - reason: reuse across tasks is what sets this skill apart from `deliver-subagent`. The cost is that its context grows
  - decided: one per role for the whole run (owner, 2026-12-27)
  - affects: FR-147

- **DEC-002** What happens to the store's MCP server, which today only forwards to the daemon?
  - disposition: human
  - owner: repository owner
  - options: keep it and let it open the store itself; remove it and use command-line tools only
  - recommend: keep it and let it open the store itself
  - reason: agents already write to the store through these tools, so their skills need no rewrite
  - decided: keep it and let it open the store itself (owner, 2026-12-27)
  - affects: FR-150

- **DEC-003** How many workers may run at once?
  - disposition: human
  - owner: repository owner
  - options: four, as today's default; no limit
  - recommend: four, as today's default
  - reason: the daemon enforced this limit; without it the lead has to follow it as a written rule
  - decided: no limit (owner, 2026-12-27)
  - affects: FR-145

## Requirements

- **FR-105** A write to a files store from a session sharing it reports a result that matches the store.
  - check: `bash skills/store-contract/scripts/test-store-concurrency.sh`
  - Scenario: two sessions write at once
    - Given two sessions share one files store
    - When each appends forty notes and both write the same document at the same time
    - Then every write reported as applied is in the store and no write reported as failed is

- **FR-106** A session can open a files store while another session writes to it.
  - check: `bash skills/store-contract/scripts/test-store-open-under-write.sh`
  - Scenario: a second session opens during a write
    - Given one session is appending notes
    - When a second session opens the same store
    - Then it opens and reads every note already reported as applied

- **FR-107** A write to a files store that arrives during another write waits for it and is not refused.
  - check: `bash skills/store-contract/scripts/test-store-writer-queue.sh`
  - Scenario: a second writer during a write
    - Given session A is in the middle of a write
    - When session B writes to the same store
    - Then both writes are in the store and neither session saw an error

- **FR-110** A write reported as failed is absent from a files store afterwards, and a retried tracker write lands once.
  - check: `bash skills/store-contract/scripts/test-store-failed-write.sh`
  - Scenario: a tracker reply is lost
    - Given a tracker write landed and its reply was lost
    - When the caller retries the same write
    - Then the tracker holds one note for it

- **FR-144** `deliver-roles` and `deliver-subagent` are the only delivery skills, and nothing in the repository points at `ck-deliver`, `task-lead` or `task-worker`.
  - check: `bash scripts/test-delivery-skills.sh`
  - Scenario: a stale pointer
    - Given a skill that still names `ck-deliver`
    - When the check runs
    - Then it fails and names the file

- **FR-145** Intake, the gates, the attempt budget, the stop reasons, the local merge and the run record are each defined in one place that both delivery skills use.
  - check: `bash scripts/test-delivery-skills.sh`
  - Scenario: a copied rule
    - Given a stop-reason table written in both skills
    - When the check runs
    - Then it fails

- **FR-146** The orchestrator contract defines `start`, `wait`, `result`, `send` and `stop`, each adapter says which of them its host supports, and a delivery skill refuses to run on an adapter that lacks one it needs.
  - check: `bash scripts/test-orchestrator-contract.sh`
  - Scenario: a host that cannot send
    - Given an adapter without `send`
    - When `deliver-roles` is started on it
    - Then it stops before any task and names `send`

- **FR-147** `deliver-roles` keeps one agent for each role and gives it new tasks and corrections with `send`.
  - check: `bash scripts/test-delivery-skills.sh`
  - Scenario: a second slice
    - Given an implementer that has finished one slice
    - When the next slice is ready
    - Then the same agent receives it

- **FR-148** `deliver-subagent` starts a fresh agent for every task and every retry.
  - check: `bash scripts/test-delivery-skills.sh`
  - Scenario: a failed attempt
    - Given a worker whose slice failed a gate
    - When the slice is retried
    - Then a new agent starts with the failure in its brief

- **FR-149** In both skills, the oracle writer, the implementer and the reviewer of a slice are three different agents at tiers 2 and 3.
  - check: `bash scripts/test-delivery-skills.sh`
  - Scenario: an implementer asked to review
    - Given the agent that implemented a slice
    - When the slice needs review
    - Then another agent reviews it

- **FR-150** No skill or script needs a running server: each store tool opens the files store or calls the tracker itself.
  - check: `bash scripts/test-no-daemon.sh`
  - Scenario: a clean machine
    - Given no process listening and no daemon home folder
    - When each store tool runs one call against a files store
    - Then every call succeeds

- **FR-151** The tracker key is read from the key file the caller names and is sent only to that tracker's origin, and its value appears in no argument, output, log or store record.
  - check: `bash scripts/test-key-not-printed.sh`
  - Scenario: a call that fails
    - Given a key file holding a sentinel value and a tracker that rejects the call
    - When a store tool runs
    - Then the sentinel appears in nothing the tool prints or writes

- **FR-152** `evidence-study` collects each worker's findings through the orchestrator contract.
  - check: `bash scripts/test-delivery-skills.sh`
  - Scenario: a study worker finishes
    - Given a study worker started through the contract
    - When it ends
    - Then the lead takes its findings from `result` and records them in the store

## Removed from session-inbox

| Id | Was | Why it goes | Retired check |
|---|---|---|---|
| FR-108 | only the daemon reads the key | no daemon; FR-151 replaces what can still be held | `test-key-custody.sh` |
| FR-109 | local callers with a role token only | nothing listens | `test-server-access.sh` |
| FR-111, FR-112 | returns persist in the lead's inbox | the host keeps the agent's result | `test-inbox-return.sh`, `test-inbox-restart.sh` |
| FR-113 | repeated returns recorded once | a result is read, not delivered | `test-inbox-repeat.sh` |
| FR-114, FR-117 | routing, cancel, reassign, due date | `start`, `send`, `stop`; due dates are dropped | `test-inbox-route.sh`, `test-inbox-controls.sh` |
| FR-115, FR-118 | worker token and refused writes | no tokens; a worker staying out of the store is a written rule | `test-store-worker-refused.sh`, `test-role-tokens.sh` |
| FR-116 | callers unaffected by that change | the change it guarded is done | `study-store.ts --self-test` |

## Quality

- **Security:** weaker than before, by the owner's choice. Every process that uses the itsaplan store reads the key,
  and nothing enforces that a worker leaves the store alone.
- **Reliability:** FR-105 to FR-107 and FR-110. Tracker writes are no longer paced or queued by one process.
- **Limits of the checks:** `test-delivery-skills.sh` and `test-orchestrator-contract.sh` read the skills' text. They
  cannot show that an agent follows it.
