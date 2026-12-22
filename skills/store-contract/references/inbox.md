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

## The lead's loop

1. **Route.** For each task, call `inbox_route`. On `started`, start the worker now with its brief. On `queued`,
   do not start it. Keep its workerId, specialty and brief inputs until `inbox_promote` returns its taskId.
2. **Promote when a slot frees.** After each `inbox_wait` result, call `inbox_promote` until it returns null. A
   return or a held return can free a slot, and the wait result does not say which one did. Start the worker of
   each taskId that promote returns, with the inputs kept at step 1.
3. **Wait.** Call `inbox_wait` with the leadId, the taskIds of the tasks started and not yet seen returned, and a
   `timeoutMs` of at most 45000. Call it again while the result carries `next`. A pending task with a hold reason is
   reported with that reason, and it stays pending.
4. **Read, record, ack.** For each returned file: `inbox_read` and save the text; record the result as a store note
   on the task; then `inbox_ack` with that note's id. Acknowledging before the note is recorded is refused.
5. **Correct.** To correct a running task, append a note to its task node whose body begins `for: <workerId>`. A
   correction is not a route, a start or a cancel. The worker applies it before its next step.

## Held, repeated and replied returns

- **Held.** A held return takes one reason: `usage-limit`, `sign-in`, `server-busy` or `agent-restarting`. It frees
  the slot. The task stays pending until the lead routes it again.
- **Repeat.** The same text for the same task and state is recorded once, and the second copy is marked as a repeat.
- **Reply.** Different text for the same task and state is recorded as a reply to the first, which is never changed.
- **Cancel.** `inbox_cancel` frees the slot and keeps the task out of the wait. It does not stop a worker that is
  already running, because the T3 CLI has no stop verb.
- **Overdue.** A task with a due date is reported as overdue by `inbox_wait` once that date passes.

## The worker's brief

The brief states, in this order:

- `access: worker`, its specialty, its workerId, its taskId and its leadId.
- The profile to load: `skills/store-contract/profiles/<specialty>.md`. A profile says what the specialty does. It
  does not widen what the worker may call.
- That it reads the notes on its taskId between steps. A note beginning `for: <workerId>` is a correction, and the
  worker applies it before the next step.
- That it returns with `inbox_return` when it is done, has failed, or is held, and with which reason.
- The task itself: its item, its spec and plan step, and its declared files.

`access: worker` is a request, not a guarantee. Until the daemon refuses a worker's writes other than
`inbox_return` by its token, a worker that omits the access argument is treated as a lead. Do not rely on the
declared access for safety.

## Status

Routing, the worker's return, wait, read, the note and ack were run together through the store server on
2026-12-22, against a throwaway files store, with a worker started as a T3 thread. The starting of worker threads
from a route is checked there by hand only; `test-inbox-launch.sh` covers the daemon side.
