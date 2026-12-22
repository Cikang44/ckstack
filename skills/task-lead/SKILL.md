---
name: task-lead
description: Run the lead side of routed tasks. Hand each task to a named worker through the store daemon's inbox, start the worker when the route says started, promote queued tasks when a slot frees, wait for returns, read and record each one, acknowledge it, and correct a running task. Use when a lead agent has tasks to hand out and collect. Not for a study's fact collection (evidence-study does that) and not for code slices (auto-deliver does that).
---

# Task lead

The lead routes tasks to workers through the store daemon's inbox and collects what they return. The daemon keeps the
slots, the routing notes and the return files, so the lead never counts slots itself. The loop below is the procedure.
The tools, their arguments and the file layout are in the [inbox reference](../store-contract/references/inbox.md).

## Before you start

- The store is chosen (store-select), and the daemon is running. `workspace-init` reports whether it listens.
- Each task exists on the store, with a taskId and a specialty that has a profile in `store-contract/profiles`.
- Route, promote, wait, read and ack are MCP calls through the study store's server. From a shell, the `inbox.ts`
  command offers tasks, list, wait, read, ack, archive and restore, but not route or promote.

## The loop

1. **Route.** For each task, call inbox_route with its taskId, leadId, workerId and specialty. On `started`, start the
   worker now, with the brief under Launching a worker below. On `queued`, do not start it. Keep its
   workerId, specialty and brief inputs until a promote returns its taskId.
2. **Promote when a slot frees.** After each wait result, call inbox_promote until it returns null. A return or a held
   return frees a slot, and the wait result does not say which one did. Launch the worker for each taskId a promote returns, as under Launching a worker below.
3. **Wait.** Call inbox_wait with the leadId, the taskIds you started and have not yet seen returned, and a timeoutMs of
   at most 45000. Call it again while the result carries `next`. A pending task with a hold reason stays pending, and you
   report that reason.
4. **Read, record, ack.** For each returned file, call inbox_read and save its text. Record the result as a store note on
   the task. Then call inbox_ack with that note's id. An ack is refused until the note is on the task, so record first.
5. **Correct.** To correct a running task, append a store note whose body begins `for: <workerId>`. A correction is not a
   route, a start or a cancel. The worker reads it before its next step.

## Launching a worker

A routed worker is a T3 thread, and nothing starts it for you. When a route or a promote says to start a worker, the
lead's session launches it, one thread per routed task:

- **Tool:** `t3_thread_launch`, in the project the task belongs to.
- **Run mode:** `runtimeMode` set to `full-access`, the owner's setting for worker threads.
- **Message:** the brief below, with its fields filled in, sent as written.

```
Load the task-worker skill and follow it.
access: worker
specialty: <specialty>
workerId: <workerId>
taskId: <taskId>
leadId: <leadId>
profile: store-contract/profiles/<specialty>.md
task: <the item, its spec and plan step, and the declared files>
```

The first line is what loads the worker's protocol, so keep it exact. After launching, wait with the wait step. Do not
poll the thread for its status.

## Held, repeated and replied returns

- **Held.** A held return names one reason: usage-limit, sign-in, server-busy or agent-restarting. It frees the slot, and
  the task stays pending until you route it again.
- **Repeat.** The same text for the same task and state is recorded once, and the repeat is marked. Nothing to do.
- **Reply.** Different text for the same task and state is recorded as a reply to the first return, which is never
  changed. Read the reply as well.
- **Cancel.** inbox_cancel frees the slot and keeps the task out of the wait. It does not stop a running worker: the T3 CLI
  has no stop verb. A return for a canceled task is refused.
- **Due.** inbox_set_due sets a due date. inbox_wait reports the task as overdue once it passes.
- **Archive.** inbox_archive moves a lead's inbox away. It is refused while any return in it is unread. inbox_restore
  brings it back.

## Never

- Start a worker on a `queued` route, or on a task that no promote has returned.
- Acknowledge a return before its note is on the task.
- Route a task you do not own. The daemon refuses it, and you do not work around the refusal.
- Write a worker's result yourself, or mark a task done for a worker that has not returned.
- Treat a cancel as a stop. A worker that is still running keeps running.
- Call inbox_wait with no timeout, or with one above 45000.
