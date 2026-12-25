---
name: auto-deliver
description: Carry one task (tier 1, 2 or 3) to a locally merged change by running slice workers as T3 Code threads, each in its own git worktree, and settling each one through scripted gates. The orchestrator makes the workflow's decisions itself. Use when a task should run end to end without per-step steering. A prompt that is not a task, or a study request, is refused, not delivered.
---

# auto-deliver

`<skills>` is the folder that holds the skills: the parent of this skill's base directory (`skills/` inside ckstack). Run commands from the project's root.

An orchestrator that runs a task to a local merge. It decides with rules, scripts and artefacts. Workers do the
creative work. The only items a human decides are the ones that change this skill or the default branch.

The integration branch is `integration/<feature>`, cut from the default branch when the feature starts. Slices merge into it, never into the default branch.

Design decisions: the **worker writes the oracle**; the agent **may merge locally** into the integration branch;
**tier 3 goes through auto-deliver**, and its approval is the orchestrator's gates, not a separate reviewer.

## Roles

| Role | Who | Does | Does not |
|---|---|---|---|
| Orchestrator | this skill, run by the parent thread | intake, tier and id, slice plan, launches workers, settles each slice with the gates, resolves merge conflicts, merges locally | write code or the oracle; approve work it did not check |
| Worker | a T3 thread, one per slice, in its own worktree | writes the oracle first, makes it fail, implements, runs the gates it can run | merge; touch the default branch; edit its oracle after red; run the whole suite |
| Gates | `<skills>/ck-deliver/scripts/sliceloop.py` and `<skills>/store-contract/scripts/check-boundary.ts` | decide pass or fail | judge |

## Human-only items

Only these stop the run for a human. The orchestrator never answers them.

1. A merge to the default branch. The final merge is always the human's.
2. A change to this skill, to the gates, or to the rules in this file.

Everything else is the orchestrator's work and is recorded with its source (see *Record*).

**Open questions proceed on their recommendation.** In an auto-deliver run, or a run another agent orchestrates,
a question that is not one of the two items above proceeds on its recommendation. Each question carries at least
two options and a recommended option with a reason, and the orchestrator takes the recommendation as the answer and
records it with the flag `proceeding on recommendation`, source `orchestrator`. The owner can override it afterwards.
The two human-only items never proceed on a recommendation: they stop the run with the reason. In an interactive
run with a person present, a question waits for that person's answer.

## Procedure

### 1. Intake

`python3 <skills>/ck-deliver/scripts/intake.py classify "<prompt>"`.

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

Run `python3 <skills>/ck-deliver/scripts/intake.py frame <file>`. Exit 1 means the frame is not finished: fix it and
run again. The orchestrator does not stop for a human here.

### 3. Plan the slices

- Tier 1 and 2: one slice, unless the frame names more. A slice is under about 400 changed lines.
- Tier 3: the task list from `plan-to-tasks`, or the factory's split. Each task is one slice.
  Before the first slice, `python3 <skills>/prd-pipeline/scripts/route.py --tier 3 specs/<feature>` names the next
  step. Run what it names. Do not stop for it unless it is `stop`.

Before the first slice, the orchestrator checks that `node_modules/` (and any other install output) is in
`.gitignore`. Dependency folders are untracked files to the gates, so an unignored one fails the size gate.

Write `specs/<feature>/slices.json`: for each slice, its id, requirements, dependencies, the **declared files as exact
paths** (a directory fails the scope gate), its **base commit** (the integration commit the slice starts from), and
its **hot files**.

**Hot files** are files that many slices change: workspace configuration, lock files, package manifests, and shared
modules. Slices that share a hot file run in sequence, never in parallel. Slices with no shared hot file and no
dependency may run in parallel.

### 4. Launch a worker for a slice

The orchestrator launches **one T3 thread per slice** with `t3_thread_launch`:

- `workspaceStrategy`: `{ type: "worktree", branch: "ad/<feature>/<slice>", baseRef: "integration/<feature>", startFromOrigin: false }`
  (the integration branch is local, so the base is local);
- `runtimeMode`: `auto-accept-edits`.

Several slices run at once when step 3 allows it. The orchestrator waits with `t3_thread_wait` (with
`untilOutput`) and reads the result with `t3_thread_read`. It does not send messages to hurry a worker.

The brief gives the slice's requirements, its declared files, the oracle command, and the gate commands. The worker
must:

1. install the project's dependencies in its worktree (`bun install --frozen-lockfile`, or the project's equivalent);
2. write the oracle;
3. run `python3 <skills>/ck-deliver/scripts/sliceloop.py red --repo . --oracle "<command>"` and get exit 0 (exit 1
   means the oracle already passes, so the slice is not ready; exit 2 means it did not run, so fix the oracle);
4. implement, staying within its declared files;
5. commit on its branch, with the commit message's trailer;
6. end with one line: `DONE: ready` or `DONE: failed: <reason>`.

The worker has 15 steps. A slice that needs more is split first.

**Suite-level oracles.** A check that runs the whole suite (or a runner that does) is a suite-level oracle. A worker
never runs it in its worktree. The orchestrator runs it on the integration head after each merge. Suite-level checks
are excluded from the runner, and from any run that would recurse through them.

**Oracle integrity.** Once the oracle has gone red, the orchestrator records its hash in `specs/<feature>/oracle.sha`.
Every later gate run compares the hash. A changed oracle fails the gate; the orchestrator does not accept it.

### 5. Settle a slice

When the thread finishes, the orchestrator runs its own checks from the worktree's branch:

1. Check the oracle hash against `oracle.sha`, then run the oracle yourself. It must pass after the change.
2. Run `sliceloop.py gates --repo <worktree> --base <slice base commit> --declare <exact files> --oracle "<command>"`.
   The base is the slice's base commit from `slices.json`, never the moving integration head. Read the gate's `ok`
   field from its JSON output: a gate that does not run counts as not passed.
3. If the gates pass, merge locally:
   `sliceloop.py merge --repo . --branch ad/<feature>/<slice> --into integration/<feature>`. It refuses the default branch.
4. If a gate fails, run `sliceloop.py attempt --state specs/<feature>/attempts.json --failure "<what failed>"`
   and launch a fresh worker for the same slice with the failure in its brief. Exit 1 means the budget of 3 is spent:
   stop with `stopped-budget`.

Settling uses only the orchestrator's own gate runs. Never settle on the worker's word.

**Before each merge**, the orchestrator rebases the branch onto the current integration head and re-runs its gates on
the rebased branch. A conflict is resolved by the orchestrator, not by stopping: a list file (such as a config
`include` array or a dependency list) takes the union of both sides, regenerates any lock file with the project's
install command, and runs the gates again. A merge that still fails its gates is not merged; it counts as a failed
attempt.

**Scope amendments.** A worker may change a file outside its declared list only when its own check requires the
change. The orchestrator adds the path to the slice's declared list, gives the reason in the commit message and names
the task, and gates again with the amended list. Each amendment is recorded on the item (`orchestrator` source).

**Size exceptions.** A slice over the bound is merged only when its cause is a generated file, or a rewrite that
git does not detect as a rename. The orchestrator gates it with an explicit `--limit N`, set to the slice's real size
plus a margin, names the cause in the commit message, and records the exception on the item. A hand-written change
that could be split is split, not excepted.

### 6. Done

When every slice is merged into `integration/<feature>`, the orchestrator writes the merge packet: oracle first, then gate
results, attempts, and what was not checked. Stop with `done-local`. It records each local merge as a comment on the
item. The final merge to the default branch is human-only; the run then stops with `stopped-human`. Only then is the
item marked done, and only after that merge is observed. The orchestrator never marks an item done on a local merge.

## Stop reasons

| Reason | Meaning |
|---|---|
| `done-local` | every slice is merged into `integration/<feature>`; the final merge is still open |
| `stopped-human` | the final merge to the default branch is the human's |
| `stopped-refused` | intake refused the prompt (a study, or not a task) |
| `stopped-unfinished` | the frame could not be completed from the prompt, or the step cap was reached |
| `stopped-budget` | a slice spent its attempts |
| `stopped-gate` | a gate failed and was not fixed in budget |
| `stopped-merge` | a conflict could not be resolved with its gates passing |
| `stopped-no-protocol` | a worker ended without its final line, after one reminder |
| `stopped-limit` | the account's usage limit was reached (detected by its text) |

## Worktrees and threads

- Slice workers are T3 threads launched with `t3_thread_launch` (see step 4). A thread is started for each slice, not
  for each request.
- `t3_worktree_list` and `t3_worktree_status` show what a run holds. Remove a worktree only after its slice is
  settled or stopped.
- Stop a thread you no longer need with `t3_thread_interrupt`, then check its worktree is clean before anything
  else commits in it.
- A worker that fails the same slice twice is stopped and reported. Do not launch a third.

## Never

- Approve a default-branch merge, or change this skill or its gates.
- Settle a slice on a worker's own account of its gates.
- Count a gate that did not run as a pass.
- Let a worker edit its oracle after red (the hash check enforces it).
- Let a worker run the whole suite in its worktree.
- Mark an item done on a local merge.
- Print or log key files. A usage-limit reply is a stop, not a result.
- Start a study, or ask a human to commission one.
- Let a human-only item proceed on a recommendation, or take a recommendation as an answer without its flag.

## Record

Every decision is a touch on the item: the step, the question or gate, the answer, and its source. The sources are
`rule` (tier and id), `gate` (pass or fail), `orchestrator` (intake, planning, conflict resolution, amendments and size
exceptions), and `human` (the two human-only items). A decision whose source is missing is a defect, and the run stops
on it. An answer taken from a recommendation carries the flag `proceeding on recommendation`.

## Not built yet

- The orchestrator's wait-with-deadline and stop are not built, so a run stops on its budget, its
  step cap or a refusal. It is not stopped from outside.
- The oracle hash check in step 4 and step 5 is performed by the orchestrator by hand. No script enforces it.
- The tier rule and the `Tier confirmed by:` line are the orchestrator's by design. Whether the rule matches the
  factory's tier decisions is unchecked. It needs the tier study before it is trusted.
- No cost ceiling is set.
- `<skills>/prd-pipeline/scripts/route.py` returns options but no recommendation or reason field, so a router question
  reaches the owner without one. The prose in `ck-deliver` and `factory-router` carries it until the field is added.
