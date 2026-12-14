---
name: conductor
description: Route tracker work items to agent runs and keep the board honest, on any runtime and any tracker. Use when a work item should start, answer, steer or cancel an agent run; when designing or changing a conductor, runtime adapter or tracker adapter; or when a note mentions plane_run, plane_ask, /paseo, or paseo-plane. Current adapters are T3 Code (runtime) and itsaplan (tracker); Paseo and Plane are legacy.
---

# Conductor

The conductor turns a tracker work item into agent runs and writes the outcome back. It is
defined against two ports. The invariants below are written against the ports, so they hold
whichever platforms fill them.

| Port | Operations | Current adapter | Legacy adapter |
|---|---|---|---|
| Runtime | start, ask, run in a worktree, steer, cancel, wait with a deadline, answer a permission request, output schema, usage, one run per item | `references/t3-code.md` (T3 Code) | Paseo, `references/legacy-paseo-plane.md` |
| Tracker | read an item and its comments, post a marked comment, idempotent write, set state, set and read labels, read a change feed, read documents | `references/itsaplan.md` (itsaplan) | Plane v1, `references/legacy-paseo-plane.md` |

Load the adapter reference for the platform you use. Do not load the others.

**Verified:** 2026-12-11 against T3 Code CLI v0.1.15, the live itsaplan API, and paseo-plane (now ck-conductor)
`dedc832`. A platform note older than the platform's current release is stale. Re-verify before
relying on it.

## Invariants

These hold on any platform. The column says what enforces each one. **Code** means a test or the
implementation enforces it. **Prose** means only this skill or a prompt says it, so it is a request
and not a guarantee. An invariant enforced only in prose must be named as such when relied on.

| ID | Invariant | Enforced by |
|---|---|---|
| C1 | A run starts only from an explicit trigger on the item: a state in the route's from-states, or the trigger label. The conductor's own writes never start a run. | code (paseo-plane `route-policy.ts`) |
| C2 | At most one non-terminal run per (mode, item). A second run request on a live item is coalesced into that run as a steer, and the reply says so. It never starts a second worker. | code (partial unique index and coalesce) |
| C3 | Research and questions are answered on the item, as a comment. An answer that stays in the requester's context is invisible to the board and to the next agent. | prose |
| C4 | Only the conductor's outbox writes external state. Roles return a report and stop. A command that replies posts through the same outbox. | code for the outbox; prose for "roles have no tracker access" |
| C5 | Every external write is idempotent on a stable external id. Where the tracker has no such field, the adapter writes a marker into the body and checks for it before posting. | code |
| C6 | Each role turn posts one comment headed `[role:<role>][run:<run>][seq:<n>]`, so a flat comment stream can be ordered and deduplicated. | code |
| C7 | A board state or label the conductor cannot apply is logged and skipped, not fatal. Check the log before assuming a label applied. | code |
| C8 | Stop a run by cancelling it. Never stop one by deleting the item. | prose |
| C9 | Artefacts (spec, plan, delta) are files in the repository, referenced from the item by path. The item body belongs to the person who wrote the requirement. | prose |
| C10 | Local operator commands are authorised by the local socket, not by a tracker identity. Any runtime-neutral trigger rule must still admit this non-tracker path. | code |
| C11 | Acceptance is not completion. A reviewer's accept parks the run in review. The item reaches Done only when a merge is observed, or the route's merge signal arrives. A run that waits past the merge window fails. Items with no merge (doc, tracker or config edits) reach Done only with a comment stating their done test and its measured result. | code for merges (paseo-plane `conductor.ts`, F1.14); prose for the non-merge case |

C2 has a defect today. The coalesced steer carries the item's name as its text, not the requester's
text (see `references/legacy-paseo-plane.md`, "Known defects"). The invariant is right and the
implementation is wrong. Fix the implementation; do not weaken C2.

## Commands

The commands are platform-neutral. Each adapter maps them onto its own operations.

| Command | Meaning | Writes to the tracker |
|---|---|---|
| `ask` | one answer on the item; no code change | a reply comment |
| `research` | plan and fan out researchers; post the finding | a finding comment; no diff |
| `run` | change code for the item, in its own worktree on its own branch | comments and state |
| `steer` | add guidance to a live run | a "steering queued" comment |
| `cancel` | stop a live run | a state comment |

Choose by cost. `ask` and `research` produce no diff and are cheap. `run` is the only command that
writes code. Use `research` for "investigate", "compare" or "how does X work", and never answer those
from your own context. The topic must be a question, not a task: "Where is retry backoff
configured?" works, and "Make retries work" is a `run`.

The legacy `paseo-plane` names are `plane_ask`, `plane_research`, `plane_run`, `plane_steer` and
`plane_cancel`. They are the same five commands.

## Runtime port

A run is a runtime-owned unit of agent work. The adapter must provide each operation in the
Runtime row of the table at the top. For each operation, the adapter reference records one of
three statuses: **native** (the platform does it), **partial** (it does it in some form, with a gap),
or **absent** (the platform does not do it, so the adapter must build it or the command is dropped).
Record the status with a source. Do not set it from memory.

## Tracker port

The tracker is the system of record for the item. The adapter reads the item, writes comments,
moves states, sets labels, and reads a feed. Reads that can truncate must say so. A truncated read
that looks complete is the failure this port exists to prevent. Each operation gets a status in
the tracker adapter reference, in the same three statuses.

## Adopting a conductor on a platform pair

1. Pick the runtime and the tracker. Load their two adapter references.
2. For each port operation, record its status and its source.
3. For each **absent** operation, either build an adapter workaround or drop the command that
   needs it. Record which, and why.
4. Run the conformance checks below against the real platform before trusting the adapter. Each
   check tests one invariant.
   - **C2:** request a second run on a live item. Expect the same run id, a steer reply, and no second worker.
   - **C5:** post the same marked comment twice. Expect one comment.
   - **C7:** set a label that does not exist. Expect a log line, no exception, and an unchanged board.
   - **Truncation:** read a set with more rows than the requested limit. Expect the read to report incomplete, not complete.
   - **Wait deadline:** wait on a run that outlives the deadline. Expect a timeout result, with the run still alive.
5. If a check fails, the adapter is wrong, not the invariant. Fix the adapter, or narrow the command.

## Working on this skill

- Cite this skill. Do not restate its invariants in another skill. The `prd-pipeline` Plane
  section is now a pointer, and the other skills cite it by its heading.
- A prose-only invariant is a request. When a rule must always hold, move it into code and change
  its row here to **code**.
- Keep platform facts out of this file. They belong in the adapter reference, each with its date
  and source.

## Store

Owns the tracker writes for work items: its comment convention and command table are defined in this skill. Every write it makes follows the shared rule, [../store-contract/references/store-rules.md](../store-contract/references/store-rules.md).

Boundary check, run before an item is marked Done: `bun skills/store-contract/scripts/check-boundary.ts --skill conductor --item <nodeId>`.

Vocabulary: a state is one of `backlog`, `todo`, `in-progress`, `done`, `canceled`, and a label is one listed in [store-contract section 6](../store-contract/references/store-contract.md#6-statuses-and-the-label-vocabulary). Check a state before reporting it: `bun skills/store-contract/scripts/check-boundary.ts ... --state <state>` refuses one outside the vocabulary.
