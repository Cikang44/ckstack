Verified 2026-12-11 against T3 Code CLI v0.1.15 (help text, MCP schemas, and one throwaway live run, S-004). Facts: /tmp/conductor-study/LEDGER.md F2.x, F5.x. Transport: the T3 CLI (`t3`). MCP is not used, because the daemon has no proof-bound session.

## Operations

| Runtime operation | T3 mechanism (CLI verb + flags) | Status | Fact |
|---|---|---|---|
| start | `t3 thread start [flags] <project> <message>`; prints the thread id. Pass `--provider` and `--model` (see CLI surface) | native | F2.1, F5.13 |
| ask | `t3 thread start` without `--worktree`; follow-ups via `t3 thread send`. "One turn" is a convention, not a mode | partial | F2.2, F2.10 |
| run in a worktree | `t3 thread start --worktree <branch\|tag\|commit> --branch <name>` | native | F2.2 |
| steer | `t3 thread send`. It queues a next turn and does not steer the running turn. Behaviour change | behaviour change | F2.6 |
| cancel | None in the CLI. `plane_cancel` returns a typed unsupported error | dropped | F2.1 |
| wait with a deadline | `--wait` has no timeout. The adapter polls `t3 thread show --json` against its own deadline. The poll cannot stop a run | partial (poll only) | F2.5 |
| answer a permission request | Dropped. The CLI has no answer verb. A run that waits exits 2, and the adapter fails it with a typed error | dropped; permission path untested | F2.4, F2.8, F5.8, F5.12 |
| output schema | `--output-schema <file>` on `start` and `send`; `--wait --json` prints the result as `output` | native | F2.3 |
| usage and cost | Tokens: per completed turn, `turnTokenUsage` with `usageStatus: complete`, in the state database, not the CLI. Dollar cost: none | partial (tokens yes, dollars no) | F5.7 (supersedes F2.7) |
| one run per item | none for thread runs. `thread start` has no idempotency key; `workflow start --key` covers workflow runs only | partial | F2.9, F2.10 |

## CLI surface

- `t3 thread` verbs: `list`, `start`, `send`, `show`. All four accept `--json` (F2.1).
- `thread start` flags, from `t3 thread start --help`: `--worktree`, `--branch`, `--title`,
  `--generate-title`, `--provider` and `--model` (must be passed together), `--option id=value`,
  `--output-schema <file>`, `--wait`, `--json`.
- **No default model:** without `--provider` and `--model`, `t3 thread start` exits **1** with
  "the project has no default model". With both flags, the run started (F5.13).
- `send` takes `--output-schema` and `--wait` (F2.3, F2.4). `show` takes `--messages` (F2.7).
- Exit codes with `--wait`, as the help states them: **1** = the run failed; **2** = the run waits
  for an answer. The success code is not stated (F2.4). The exit-2 run in the probe was a user
  question, not a permission request (F5.12).
- **Warning:** an unknown verb prints the parent help and exits **0**. The probes `t3 thread
  cancel`, `interrupt` and `wait` all did this (F2.1). A script that checks only the exit code
  reads a typo as success. Check the verb against `t3 thread --help` first.

## Routed workers

A routed worker is a T3 thread started for one task in a lead's inbox. The daemon routes and queues it;
SKILL.md, "Routing a task to a worker", says what each side does. The runtime stays the CLI. The inbox
calls (`inbox_route`, `inbox_promote`, `inbox_wait`) are daemon calls, made through the study-store MCP
shim, not T3 runtime calls.

- **Start.** `t3 thread start --worktree <branch> --branch <name> --provider <p> --model <m> <project> "<brief>"`,
  without `--wait`. The brief is the message. Pass `--worktree` and `--branch` for a worker that changes
  code. Pass `--provider` and `--model` together: a project with no default model makes the start exit 1
  (F5.13). The command prints the thread id.
- **Record.** The daemon does not store thread ids. The conductor keeps the thread id with the taskId and
  workerId, for the life of the task.
- **When.** Start only on `started`, or on a taskId that `inbox_promote` returns. A queued worker is not
  started at route time.
- **Wait.** The return is the signal. The conductor waits with `inbox_wait`, and does not poll
  `t3 thread show` for a routed worker. The poll in the Runtime table is not used for these workers.
- **Correct.** A correction is a note on the task node, not a message to the thread. `t3 thread send` to a
  busy thread queues a next turn (F2.6), so the correction could land late. The worker reads its notes
  between steps.
- **Status.** Not run live. No routed worker has been started against the CLI. `test-inbox-launch.sh`
  covers the daemon calls only.

## MCP surface (not used)

Not used. The daemon has no proof-bound session, so the runtime transport is the CLI. The schemas
below are kept as read, for reference only.

Child runs are delegated tasks, addressed by `taskId`. The rest act on a thread, addressed by
`threadId`. Parameters are as the schemas state them.

- `t3_thread_send` (thread): `threadId`, `message`. `mode`: `auto` (starts an idle thread, steers a
  running turn, or queues), `queue` (new turn), `steer` (mid-turn update), `restart` (interrupt and
  restart). Optional `outputSchema` (read back as `output` from `t3_thread_wait`; never steers),
  `freshContext` (never steers). A send to a finished child thread starts a fresh task and returns
  a `taskId` (schema `mcp__t3-code__t3_thread_send`).
- `t3_thread_wait` (thread): `threadId`; optional `runId`, `timeoutMs` (default 30000, max 45000),
  `untilOutput`, `untilDelegatedWorkSettled`. An idle thread returns at once. On timeout, `next`
  ends the turn; without it, call again (schema `mcp__t3-code__t3_thread_wait`).
- `t3_thread_interrupt` (thread): `threadId`; optional `runId`, `stop`, `reason`. Interrupts a
  top-level thread's running turn; no effect when idle. For a delegate, use `task_cancel` (schema
  `mcp__t3-code__t3_thread_interrupt`).
- `task_cancel` (child run): `taskId`; optional `reason`. Stops the task's running and queued
  turns, its delegates and PR watches. A finished task keeps its result (schema
  `mcp__t3-code__task_cancel`).
- `delegate_task` (child run): `task`; optional `role`, `isolation` (`shared` default or
  `worktree`), `mode` (`async` default or `wait`), `timeoutMs` (wait mode only, at most 45 s; a
  timeout does not cancel the child). Not called here (schema `mcp__t3-code__delegate_task`).
- `t3_pending_request` (thread): `action` = `list` | `read` | `respond`; optional `threadId`,
  `environmentId`, `requestId`, `answers`. It answers user questions only. Its `respond` description
  says it **cannot approve a permission request** (schema, S-001; F5.8).

## Leaks and what to do about each

- **Steer (behaviour change, F2.6).** `t3 thread send` to a busy thread queues a next turn, and
  nothing is interrupted (F2.6). The conductor's steer therefore lands after the current turn, not
  during it. Status: decided. The behaviour comes from help text, not a live test.
- **Cancel (dropped, F2.1).** The CLI has no cancel verb. `plane_cancel` returns a typed
  unsupported error, and the adapter cannot stop a run. Status: decided.
- **Wait with a deadline (poll only, F2.5).** `--wait` has no timeout. The adapter polls
  `t3 thread show --json` against its own deadline. A deadline on the poll does not stop the run,
  and there is no cancel to stop it with. Status: decided; poll not built.
- **Permission answers (dropped, F2.4, F2.8, F5.8, F5.12).** A run that waits for a permission
  answer exits 2, and the adapter fails it with a typed error. The CLI has no answer verb (F2.8).
  `t3_pending_request` cannot approve permission requests (F5.8), and it is MCP, so it is not used.
  A waiting user question is failed the same way (decision, user 2026-12-11). The probe answered one
  with `t3_pending_request respond` (F5.12), and the CLI offers no equivalent. Status: dropped; permission path untested.
- **Usage and cost (partial, F5.7; supersedes F2.7).** The CLI carries no usage. The state database
  does: each completed provider turn has `turnTokenUsage` with `usageStatus: complete`, plus input,
  output, cached, cache-creation and reasoning tokens. There is no dollar cost. Read it with a
  read-only connection; the database is live, so counts move. A dollar budget would need a price
  table. That is an inference, not verified. Status: partial.
- **Ask (partial, F2.2, F2.10).** No one-turn mode exists. The adapter must treat `ask` as `start`
  or `send` without `--worktree`, and the one-turn rule is prose. Status: convention only.
- **One run per item (partial, F2.9, F2.10).** Thread start has no idempotency key. Workaround: the
  adapter records the thread id per item and checks it before starting a run. Status: not built,
  not tested.

- **Routed worker that ends without a return (open).** A thread that ends with no `inbox_return` keeps its
  slot: the daemon counts the task as running until a return arrives. The CLI has no cancel (F2.1), so the
  conductor cannot free the slot itself. `inbox_wait` keeps the task pending. The conductor reports the task
  with its thread id. Status: open; no rule is built to free the slot.

## Open questions

Each item is marked answered or not. Usage is answered. Permission and schema mismatch are not.

1. **Usage and cost (F2.7, unjudgeable).** Test: after one completed run, check whether
   `t3 thread show --json` carries usage fields. If not, read the event payload JSON in
   `~/.t3/userdata/statev2.sqlite` with a read-only connection.
   **Result (F5.7):** `t3 thread show --json` has no usage keys. The state database has
   `turnTokenUsage` with `usageStatus: complete` for each completed provider turn. Tokens only; no
   dollar cost. Status: **answered.** (The earlier "not done: needs a completed run" note is
   superseded by this result.)
2. **Permission answer for threads (F2.8).** Test: read the `t3_pending_request` schema. Then, in a
   throwaway run that exits 2, check whether any tool answers it.
   Schema read (S-001): `t3_pending_request` takes `action` = `list` | `read` | `respond`, with
   optional `threadId`, `environmentId`, `requestId` and `answers`. `list` returns user questions
   only; its description says approvals are not listed. `respond` answers a question via `answers`,
   and its description says it **cannot approve a permission request**. So this tool does not
   answer a permission request (F5.8).
   S-004 result (one throwaway run, `claudeAgent` / `claude-haiku-5-5`, project `.`):
   `t3 thread start --wait --json` **exited 2**, status `waiting`, stderr "is waiting for an answer".
   The waiting item was a user QUESTION, not a permission request. It was answered with
   `t3_pending_request respond`, and the thread then completed (F5.12). So the permission path is
   still UNTESTED.
   Status: **not answered.** Permission answers are dropped, so no CLI verb answers one (F2.8).
   Whether any MCP tool answers a permission request is untested, and MCP is not used.
3. **Schema mismatch reporting (F2.3).** Test: start a run with an `--output-schema` the agent
   cannot meet, using `--wait --json`. Record the exit code and whether `output` is absent, an
   error, or a non-matching value. Not done: no live run. Status: **not answered.**
