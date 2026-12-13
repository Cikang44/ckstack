---
name: auto-deliver
description: Carry one task (tier 1, 2 or 3) to a locally merged change by running slice workers as T3 Code subthreads, each in its own git worktree, and settling each one through scripted gates. The orchestrator makes the workflow's decisions itself. Use when a task should run end to end without per-step steering. A prompt that is not a task, or a study request, is refused, not delivered.
---

# auto-deliver

An orchestrator that runs a task to a local merge. It decides with rules, scripts and artefacts. Workers do the
creative work. The only items a human decides are the ones that change this skill or the default branch.

Design decisions: the **worker writes the oracle**; the agent **may merge locally** into the integration branch;
**tier 3 goes through auto-deliver**, and its second approval is the orchestrator's, not a human's.

## Roles

| Role | Who | Does | Does not |
|---|---|---|---|
| Orchestrator | this skill, run by the parent thread | intake, tier and id, slice plan, spawns workers, settles each slice with the gates, reviews tier 3, merges locally | write code or the oracle; approve work it did not check |
| Worker | a T3 subthread, one per slice, in its own worktree | writes the oracle first, makes it fail, implements, runs the gates it can run | merge; touch the default branch; edit its oracle after red |
| Reviewer | a second T3 subthread, tier 3 only, separate from the slice worker | re-runs the gates and reads the oracle and the diff, then reports `APPROVE` or `REJECT: <reason>` | write code |
| Gates | `skills/ck-deliver/scripts/sliceloop.py` and `check-boundary.js` | decide pass or fail | judge |

## Human-only items

Only these stop the run for a human. The orchestrator never answers them.

1. A merge to the default branch. The final merge is always the human's.
2. A change to this skill, to the gates, or to the rules in this file.

Everything else is the orchestrator's work and is recorded with its source (see *Record*).

## Procedure

### 1. Intake

`python3 skills/ck-deliver/scripts/intake.py classify "<prompt>"`.

- `task`: continue.
- `question`: answer it on the item; do not deliver it.
- `study`: refuse the delivery and report the reason on the item. Do not start a study, and do not ask a human to
  commission one.
- `unclear`: the orchestrator rewrites the prompt into the frame's fields from the prompt's own text. If a field
  cannot be filled from the text, refuse with `stopped-unfinished` and name the field.

### 2. Frame, tier and requirement id

The orchestrator writes `specs/<feature>/frame.md`: requirement id, problem, non-goals, one success measure,
blast radius.

- **Requirement id**: the next free `FR-nnn` after the highest one already in `specs/*/frame.md`.
- **Tier**: set by the blast-radius rule, not by judgement. Take the highest tier whose trigger appears in the blast
  radius text:
  - tier 3: bulk writes to a store, a migration, a payment or auth path;
  - tier 2: a new module, or a change with callers outside it;
  - tier 1: anything else.
  Write the rule used on the frame (`Tier rule: <trigger> -> tier N`).
- **`Tier confirmed by:`**: written by the orchestrator as `auto-deliver (rule <trigger>), tier N`.

Run `python3 skills/ck-deliver/scripts/intake.py frame <file>`. Exit 1 means the frame is not finished: fix it and
run again. The orchestrator does not stop for a human here.

### 3. Plan the slices

- Tier 1 and 2: one slice, unless the frame names more. A slice is under about 400 changed lines.
- Tier 3: the task list from `plan-to-tasks`, or the factory's split. Each task is one slice, run in order.
  Before the first slice, `python3 skills/prd-pipeline/scripts/route.py --tier 3 specs/<feature>` names the next
  step. Run what it names. Do not stop for it unless it is `stop`.

Write `specs/<feature>/slices.json`: slice id, requirements, declared files, dependencies. Slices with no shared files
and no dependencies may run in parallel; otherwise one at a time.

### 4. Launch a worker for a slice

Call `orchestrator_capabilities` once per thread, before the first delegate. Then launch with `delegate_task`,
`isolation: "worktree"`: the worktree comes from the platform, not from `git worktree add` in the shell. The worker's
branch is `ad/<feature>/<slice>`, based on `integration`.

The brief gives the slice's requirements, its declared files, the oracle command, and the gate commands. The worker
must:

1. write the oracle;
2. run `python3 skills/ck-deliver/scripts/sliceloop.py red --repo . --oracle "<command>"` and get exit 0 (exit 1
   means the oracle already passes, so the slice is not ready);
3. implement;
4. run `sliceloop.py gates ...`;
5. end with one line: `DONE: ready` or `DONE: failed: <reason>`.

The worker has 15 steps. A slice that needs more is split first. Follow the delegate's `next`; do not poll it or
send it messages to hurry it.

**Oracle integrity.** Once the oracle has gone red, the orchestrator records its hash in `specs/<feature>/oracle.sha`.
Every later gate run compares the hash. A changed oracle fails the gate; the orchestrator does not accept it.

### 5. Settle a slice

When the delegate finishes, the orchestrator runs its own checks from the worktree's branch:

1. Check the oracle hash against `oracle.sha`, then run the oracle yourself. It must pass after the change.
2. Run `sliceloop.py gates --repo <worktree> --base <integration commit> --declare <files> --oracle "<command>"`.
   A gate that does not run counts as not passed.
3. If the gates pass, merge locally:
   `sliceloop.py merge --repo . --branch ad/<feature>/<slice> --into integration`. It refuses the default branch.
4. If a gate fails, run `sliceloop.py attempt --state specs/<feature>/attempts.json --failure "<what failed>"`
   and launch a fresh worker for the same slice with the failure in its brief. Exit 1 means the budget of 3 is spent:
   stop with `stopped-budget`.

Settling uses only the orchestrator's own gate runs. Never settle on the worker's word.

### 6. Tier 3 review

For tier 3, before each task is merged, launch a reviewer subthread (`delegate_task`, separate from the slice
worker). Its brief: the oracle, the diff, the gate results, and the frame's success measure. It must re-run the
gates itself and reply `APPROVE` or `REJECT: <reason>`. A `REJECT` sends the slice back to step 4 with the reason, and
counts against the same attempt budget. Only `APPROVE` plus passing gates merges. The reviewer is recorded as the
second approval.

### 7. Done

When every slice is merged into `integration`, write the merge packet: oracle first, then gate results, attempts,
reviews, and what was not checked. Stop with `done-local`. The final merge to the default branch is human-only; the
run then stops with `stopped-human`, and the item is marked done only after that merge is observed.

## Stop reasons

| Reason | Meaning |
|---|---|
| `done-local` | every slice is merged into `integration`; the final merge is still open |
| `stopped-human` | the final merge to the default branch is the human's |
| `stopped-refused` | intake refused the prompt (a study, or not a task) |
| `stopped-unfinished` | the frame could not be completed from the prompt, or the step cap was reached |
| `stopped-budget` | a slice spent its attempts |
| `stopped-gate` | a gate failed and was not fixed in budget |
| `stopped-review` | the tier 3 reviewer rejected a slice twice |
| `stopped-merge` | a local merge conflicted; the orchestrator does not resolve it |
| `stopped-no-protocol` | a worker ended without its final line, after one reminder |
| `stopped-limit` | the account's usage limit was reached (detected by its text) |

## Worktrees and threads

- Subthreads are launched with `delegate_task` (isolation `worktree`). Top-level threads (`t3_thread_launch`) are only
  for a new request, never for slice work.
- `t3_worktree_list` and `t3_worktree_status` show what a run holds. Remove a worktree only after its slice is
  settled or stopped.
- Stop a delegate you no longer need with `task_cancel`, never by interrupting its thread.
- A worker that fails the same slice twice is stopped and reported. Do not launch a third.

## Never

- Approve a default-branch merge, or change this skill or its gates.
- Settle a slice on a worker's own account of its gates.
- Count a gate that did not run as a pass.
- Let a worker edit its oracle after red (the hash check enforces it).
- Let the slice worker be its own reviewer.
- Print or log key files. A usage-limit reply is a stop, not a result.
- Start a study, or ask a human to commission one.

## Record

Every decision is a touch on the item: the step, the question or gate, the answer, and its source. The sources are
`rule` (tier and id), `gate` (pass or fail), `reviewer` (tier 3 approval), `orchestrator` (intake and planning), and
`human` (the two human-only items). A decision whose source is missing is a defect, and the run stops on it.

## Not built yet

- The orchestrator's wait-with-deadline and stop are not built in the conductor, so a run stops on its budget, its
  step cap or a refusal. It is not stopped from outside.
- The tier rule and the `Tier confirmed by:` line are the orchestrator's by design. Whether the rule matches the
  factory's tier decisions is unchecked. It needs the tier study before it is trusted.
- No cost ceiling is set.
