# Inbox: routing, returns and the worker's brief

The store daemon's inbox is how a lead routes tasks to workers and reads what they return. The daemon owns
the slots, the routing notes on each task, and the return files. A lead does not count slots itself.

## The daemon's tools

Called through the study store's MCP server, or from a shell through `inbox.ts`.

| Tool | Who calls it | What it does |
|---|---|---|
| `inbox_route` (taskId, leadId, workerId, specialty) | lead | appends the routing note and returns `started` or `queued`, against the lead's `leadTaskLimit`. Refuses a missing or canceled task, and a task the lead does not own. |
| `inbox_promote` (leadId) | lead | starts the lead's oldest queued task when a slot is free. Returns its taskId, or null. |
| `inbox_wait` (leadId, taskIds, timeoutMs) | lead | waits, at most 45 s, until each watched task has a return. Returns the returned tasks, the pending ones with their hold reasons, and `next` while any is pending. |
| `inbox_read` (leadId, file) | lead | returns a return's text. Changes nothing. |
| `inbox_ack` (leadId, file, noteId) | lead | marks a return read. Allowed only once the store note that records the return is on the task. |
| `inbox_cancel`, `inbox_set_due`, `inbox_archive`, `inbox_restore` | lead | cancel a routed task, set a due date, archive or restore a lead's inbox. |
| `inbox_return` (workerId, taskId, taskState, text, reason) | worker | the worker's only write: its result, as `done`, `failed` or `held`. |

The shell command `inbox.ts` offers `tasks`, `list`, `wait`, `read`, `ack`, `archive` and `restore`. It has no
route, promote or return, so a worker's return goes through the MCP tool.

On itsaplan, a route, a promotion and a cancel also move the task's board column: in-progress when it starts, todo when it is queued, canceled when it is canceled. A return leaves the column unchanged, because Done waits for an observed merge. A files store has no columns, so it skips the move.

## The lead's loop

The lead's procedure is the task-lead skill (`skills/task-lead/SKILL.md`). The tools above are what it calls.

## Held, repeated and replied returns

- **Held.** A held return takes one reason: `usage-limit`, `sign-in`, `server-busy` or `agent-restarting`. It frees
  the slot. The task stays pending until the lead routes it again.
- **Repeat.** The same text for the same task and state is recorded once, and the second copy is marked as a repeat.
- **Reply.** Different text for the same task and state is recorded as a reply to the first, which is never changed.
- **Cancel.** `inbox_cancel` frees the slot and keeps the task out of the wait. It does not stop a worker that is
  already running, because the T3 CLI has no stop verb.
- **Overdue.** A task with a due date is reported as overdue by `inbox_wait` once that date passes.

## The worker's brief

The worker's protocol and what its brief holds are the task-worker skill (`skills/task-worker/SKILL.md`).

## Status

Routing, the worker's return, wait, read, the note and ack were run together through the store server on
2026-12-22, against a throwaway files store, with a worker started as a T3 thread. The starting of worker threads
from a route is checked there by hand only; `test-inbox-launch.sh` covers the daemon side.
