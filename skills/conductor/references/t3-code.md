Verified 2026-12-11 against T3 Code CLI v0.1.15 (help text and MCP schemas; no live run). Facts: /tmp/conductor-study/LEDGER.md F2.x.

## Operations

| Runtime operation | T3 mechanism (CLI verb + flags, or MCP tool) | Status | Fact |
|---|---|---|---|
| start | `t3 thread start [flags] <project> <message>`; prints the thread id | native | F2.1 |
| ask | `t3 thread start` without `--worktree`; follow-ups via `t3 thread send`. "One turn" is a convention, not a mode | partial | F2.2, F2.10 |
| run in a worktree | `t3 thread start --worktree <branch\|tag\|commit> --branch <name>` | native | F2.2 |
| steer | CLI: none. MCP: `t3_thread_send` with `mode: "steer"` | absent (CLI) | F2.6 |
| cancel | CLI: none. MCP: `t3_thread_interrupt` for a thread's turn; `task_cancel` for a delegated task | absent (CLI) | F2.1, F2.10; schemas read |
| wait with a deadline | CLI `--wait` has no timeout. MCP: `t3_thread_wait` with `timeoutMs` | absent (CLI) | F2.5 |
| answer a permission request | CLI: no thread-level verb; `--wait` exits 2 when the run waits for an answer. MCP `t3_pending_request` exists, schema not read | absent | F2.4, F2.8 |
| output schema | `--output-schema <file>` on `start` and `send`; `--wait --json` prints the result as `output` | native | F2.3 |
| usage and cost | tokens: per completed turn, `turnTokenUsage` with `usageStatus: complete` in the state database (not the CLI). Dollars: none | partial (tokens yes, dollars no; CLI no) | F5.7 (supersedes F2.7) |
| one run per item | none for thread runs. `thread start` has no idempotency key; `workflow start --key` covers workflow runs only | partial | F2.9, F2.10 |

## CLI surface

- `t3 thread` verbs: `list`, `start`, `send`, `show`. All four accept `--json` (F2.1).
- `thread start` flags, from `t3 thread start --help`: `--worktree`, `--branch`, `--title`,
  `--generate-title`, `--provider` and `--model` (must be passed together), `--option id=value`,
  `--output-schema <file>`, `--wait`, `--json`.
- `send` takes `--output-schema` and `--wait` (F2.3, F2.4). `show` takes `--messages` (F2.7).
- Exit codes with `--wait`, as the help states them: **1** = the run failed; **2** = the run waits
  for an answer. The success code is not stated (F2.4).
- **Warning:** an unknown verb prints the parent help and exits **0**. The probes `t3 thread
  cancel`, `interrupt` and `wait` all did this (F2.1). A script that checks only the exit code
  reads a typo as success. Check the verb against `t3 thread --help` first.

## MCP surface for a lead agent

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

## Leaks and what to do about each

- **Steer (absent in CLI, F2.6).** A CLI `send` to a busy thread queues a next turn and interrupts
  nothing. Workaround: steer only through `t3_thread_send` with `mode: "steer"`. Status: schema
  read; not exercised live.
- **Cancel (absent in CLI, F2.1).** No CLI verb. Workaround: `t3_thread_interrupt` for a thread's
  turn, `task_cancel` for a delegated task. Status: schemas read; not exercised live.
- **Wait with a deadline (absent in CLI, F2.5).** `--wait` has no timeout. Workaround A, MCP:
  `t3_thread_wait` with `timeoutMs`. Status: schema read; not exercised live. Workaround B, CLI
  only: poll `t3 thread show --json` against your own deadline. Status: not built. A deadline on
  the poll does not stop the run, and the CLI has no cancel to stop it with.
- **Permission request (absent, F2.4, F2.8).** A run that exits 2 cannot be answered from the
  thread CLI. Workaround: none sourced. `t3_pending_request` may cover it; its schema is unread.
  Status: open (see Open questions).
- **Usage and cost (partial, F5.7; supersedes F2.7).** The CLI carries no usage. The state database does: each completed provider turn has `turnTokenUsage` with `usageStatus: complete`, plus input, output, cached, cache-creation and reasoning tokens. There is no dollar cost. Read it with a read-only connection; the database is live, so counts move. The earlier note said no table exists and no workaround exists. That is wrong.
  Token actuals are readable from the database. Dollar cost is not reported, so a dollar budget needs a price table. That is an inference, not verified. Status: partial.
- **Ask (partial, F2.2, F2.10).** No one-turn mode exists. The adapter must treat `ask` as `start`
  or `send` without `--worktree`, and the one-turn rule is prose. Status: convention only.
- **One run per item (partial, F2.9, F2.10).** Thread start has no idempotency key. Workaround: the
  adapter records the thread id per item and checks it before starting a run. Status: not built,
  not tested.

## Open questions

All three are **not done**.

- **Usage and cost (F2.7, unjudgeable).** Test: after one completed run, check whether
  `t3 thread show --json` carries usage fields. If not, read the event payload JSON in
  `~/.t3/userdata/statev2.sqlite` with a read-only connection. Not done: needs a completed run.
- **Permission answer for threads (F2.8).** Test: read the `t3_pending_request` schema. Then, in a
  throwaway run that exits 2, check whether any tool answers it. Schema read (S-001): `t3_pending_request`
  takes `action` = `list` | `read` | `respond`, with optional `threadId`, `environmentId`, `requestId`
  and `answers`. `list` returns user questions only; its description says approvals are not listed.
  `respond` answers a question via `answers`, and its description says it **cannot approve a permission
  request**. So this tool does not answer a permission request. Still open: whether any other tool
  answers one. Not done: no run that exits 2 (needs approval, S-004).
- **Schema mismatch reporting (F2.3).** Test: start a run with an `--output-schema` the agent
  cannot meet, using `--wait --json`. Record the exit code and whether `output` is absent, an
  error, or a non-matching value. Not done: no live run.
