---
name: task-worker
description: Work one routed task as a worker in a lead's inbox. Load the specialty's profile, read the task's notes between steps, apply any correction, do the work within the declared files, and return once through the store daemon with done, failed or held. Use when a session starts with a brief that names access worker, a specialty, a workerId, a taskId and a leadId. Not for routing or collecting returns (task-lead does that) and not for a study's findings format (evidence-study does that).
---

# Task worker

A worker does one task for one lead. The brief names the task, the lead and the specialty. The store holds the task
itself, and the worker's only write to the store is its return. The protocol is the steps below; the tools and the
file layout are in the [inbox reference](../store-contract/references/inbox.md).

## Access

Your brief says `access: worker`. That label is not a guarantee. The daemon decides a call's role from the token its store
server holds (FR-118): a server holding the worker token is refused every lead tool, whatever `access` a call declares. If
your session's store server holds the lead token, the daemon cannot tell you from a lead. Keep to the rule anyway, and say
in your return that your store server held the lead token. Do not read the token files under the store daemon's home, even
though your shell can reach them: reading one to call the daemon directly is outside the rule.

## Steps

1. **Load the profile.** Read `store-contract/profiles/<specialty>.md` for the specialty in your brief. A profile says what
   the specialty does. It does not widen what you may call.
2. **Read the task.** Read its item, its spec and plan step, and the declared files in your brief. Read the task's notes
   with store_list_notes on its taskId.
3. **Work within the declared files.** Change only the files the brief declares. If the work needs another file, return
   `held` or `failed` with the reason, and do not widen the scope yourself.
4. **Read the notes between steps.** A note beginning `for: <workerId>` is a correction from the lead. Apply it before your
   next step, and say in your return what you changed because of it.
5. **Return once.** Call inbox_return with your workerId, the taskId, the taskState (`done`, `failed` or `held`) and the
   text of your result. Pass a reason only with `held`. Call it once per task. A second call with different text is
   recorded as a reply the lead then reads, so do not send one to correct a mistake.

## Held, failed and unreachable

- **Held.** Return `held` with one reason: usage-limit, sign-in, server-busy or agent-restarting. A held task keeps its
  place, and the lead routes it again.
- **Failed.** Return `failed`, with what you tried and where it stopped. A failure is a result. Do not retry the work
  silently to avoid returning it.
- **Unreachable.** If you cannot reach the daemon, do not retry the return in a loop. Report the failure in your reply and
  record no finding. The lead sees nothing for this task until a return arrives.

## Never

- Write a store note or a document with store_append_note or store_write_document. Your return is your only write.
- Treat `access: worker` as a guarantee, or act as if the daemon would stop you from a lead call.
- Load another specialty's profile, or widen a profile's scope.
- Return more than once for a task.
- Stop your run to avoid returning. A `failed` return is an honest result.
