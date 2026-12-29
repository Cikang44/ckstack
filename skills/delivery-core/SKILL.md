---
name: delivery-core
description: Reference for the procedure deliver-subagent and deliver-roles share - intake, frame, slice plan, gates, attempt budget, stop reasons, local merge, run record and the orchestrator contract. Read it from one of those skills. Reference only; it is not a workflow to start on its own.
---

# delivery-core

`<skills>` is the folder that holds the skills: the parent of this skill's base directory (`skills/` inside ckstack). Run commands from the project's root.

The shared procedure of the two runners for a code change: [deliver-subagent](../deliver-subagent/SKILL.md) (a fresh
agent for every task) and [deliver-roles](../deliver-roles/SKILL.md) (one long-lived agent for each role). Start one of
those. **The rules are [ck-ship](../ck-ship/SKILL.md)'s**: tiers, the oracle and who writes it, the gates, review and
merge. This file says how to run them and does not restate or change them.

The integration branch is `integration/<feature>`, cut from the default branch when the feature starts. Slices merge into
it, never into the default branch.

## Roles

| Role | Who | Does | Does not |
|---|---|---|---|
| Orchestrator | the session running this skill | intake, frame, slice plan, starts workers, settles each slice with the gates, resolves merge conflicts, merges locally | write code; approve work it did not check |
| Oracle writer | a separate agent at tiers 2 and 3 | writes the oracle and shows it red | write the implementation |
| Worker | in its own worktree | implements, runs the gates it can run; at tier 1 also writes the oracle | merge; touch the default branch; edit an oracle after red; run the whole suite |
| Reviewer | a separate agent at tiers 2 and 3 | runs `review-code` on the slice | change code; block a merge |

At tiers 2 and 3 the oracle writer, the worker and the reviewer of a slice are three different agents. Agents are
started and read through the [orchestrator contract](references/orchestrator.md); the skill you started says whether
they are reused.

## Open questions and human-only items

Every open question this skill raises carries at least two options and one recommended option with a reason.

In an orchestrated or unattended run, a question that is not human-only proceeds on its recommendation, and the item records it as "proceeding on recommendation". In a run with a person present, it waits for their answer.

Human-only items stop in any mode and never proceed on a recommendation. The human-only items are confirming a tier 3 frame, the merge to the default branch, a study commission, and any change to a skill or its gates.

## Procedure

### 1. Intake

Read the prompt and label it, then `python3 <skills>/delivery-core/scripts/intake.py classify --kind <label> "<prompt>"`.

| label | when |
|---|---|
| `task` | the requester wants something changed, in any wording |
| `question` | they want an answer or an explanation, and no change |
| `study` | they want research commissioned before a decision (a feature that is about studies is a `task`) |
| `unsure` | you cannot tell, or the request asks for a change and a study together |

The result is one of:

- `task`: go on.
- `question`: answer it on the item (the `ask` or `research` command, factory-router, Run rules). Do not deliver it.
- `study`: stop and ask a human. Never start a study from here.
- `unclear`: ask the requester one question. In an unattended run, fill the frame from the prompt's own text; if a field
  cannot be filled from it, stop with `stopped-unfinished` and name the field.

### 2. Frame, tier and requirement id

Write `specs/<feature>/frame.md`: requirement id (the next free `FR-nnn` in `specs/*/frame.md`), problem, non-goals,
one success measure, blast radius.

Set the tier by ck-ship's blast-radius rule and write the trigger on the frame (`Tier rule: <trigger> -> tier N`).
For a vulnerability fix also write `Vulnerability fix: yes`, `Root cause:` and `Same class searched:` (where you looked
for the same kind of bug, and what you found). At tiers 1 and 2 write `Tier confirmed by: agent (rule <trigger>), tier N`. At tier 3 ask a human to confirm and to
write that line. Then `python3 <skills>/delivery-core/scripts/intake.py frame <file>`. Exit 1 means the frame is not
finished; it refuses a tier 3 frame that an agent confirmed.

### 3. Drive and plan the slices

`python3 <skills>/delivery-core/scripts/drive.py --tier <1|2|3> specs/<feature>` is a dry run: it names the next step and
runs nothing. Act on its status, then run it again. It keeps no state; the artefacts are the state.

| status | meaning | what you do |
|---|---|---|
| `ask` | the router needs a human answer | post the question with its options and recommendation, then apply the open-question rule |
| `stop` | the state cannot be trusted | report the reason, repair the artefact, run again |
| `needs-human` | the next skill is `spec-evolution` | a human approves the change before it runs |
| `handoff` | the next skill is the slice loop | plan the slices |
| `pending-invoke` | the next skill is named in the last step | load that skill and follow it, then run again |
| `no-progress` | an invoked skill left the router at the same step | stop and report; do not loop |
| `max-steps` | the step cap was reached | stop and report |

Tiers 1 and 2 are one slice unless the frame names more; at tier 3 each task from `plan-to-tasks` is one slice. Check
that `node_modules/` and other install output are in `.gitignore`, or they fail the size gate.

Write `specs/<feature>/slices.json`: each slice's id, requirements, dependencies, **declared files as exact paths**, **base
commit**, and **hot files** (configuration, lock files, manifests, shared modules). Slices that share a hot file or
depend on each other run in sequence; the others may run in parallel.

### The brief

Every `start`, and every `send` that hands over work, carries these headings in this order. Write `none` rather than
drop one. Put each thing you know from the session under its heading, and copy names, numbers, paths and commands
exactly. Leave out anything that does not bear on the slice.

- **Objective:** what to produce, with the slice and requirement ids.
- **Intent:** why it is wanted.
- **Boundaries:** what is out of scope.
- **Files:** the declared files.
- **Test command:** the oracle.
- **Decisions already made:** choices and conventions the worker must not remake.
- **Known traps:** what has broken before, or cannot be seen from the declared files.
- **Links:** what to read.
- **If something is missing:** change nothing and end `DONE: failed: blocked: <what is missing>`.
- **Report:** before the final line, a summary, assumptions made, departures from this brief, and what was not checked.

The brief is composed and checked by script. Keep what holds for every slice in `specs/common-brief.md`, write the
slice's own headings to `specs/<feature>/brief-<slice>.task.md`, and run
`python3 <skills>/delivery-core/scripts/brief.py --common specs/common-brief.md --task specs/<feature>/brief-<slice>.task.md --out specs/<feature>/brief-<slice>.md`.
Exit 1 names the empty headings: fill them and run it again. Send the worker the composed file's text unchanged.

### 4. Run a slice

1. The oracle writer (tier 1: the worker) writes the oracle, and
   `python3 <skills>/delivery-core/scripts/sliceloop.py red --repo . --oracle "<command>" --expect "<the failure it should show>" --freeze <oracle files> --frozen <checkout>/specs/<feature>/oracle-<slice>.sha` must exit 0. Exit 1 means the
   oracle already passes, so the slice is not ready. Exit 2 means it did not run (a missing command or script), which is
   not a failing test: fix the oracle. A pure refactor has no failing test; say so. The oracle is committed on the slice
   branch. Its hash file stays in the orchestrator's checkout, out of the worker's reach. At tier 1, where the worker
   wrote the oracle, read it yourself before you accept it.
2. The worker installs the project's dependencies in its worktree, implements within its declared files, commits, and
   ends with one line: `DONE: ready` or `DONE: failed: <reason>`. A slice that needs more than 15 steps is split first.

A check that runs the whole suite is the orchestrator's: it runs on the integration head after each merge, never in a
worker's worktree.

### The run record

Records go to the store the user chose for this session (`store-select`). Create one node for the run, and under it one
node per slice, titled with the slice id. Add `--record-node <slice node>` and the store flags to every `red`, `gates`,
`attempt` and `merge` below: `--store files --store-dir <folder>`, or `--store itsaplan --project <key> --base-url <origin> --key-file <path>`.
Each call then appends one note. If its output says the record was `not written`, say so in the merge packet; the
verdict stands.

When a slice stops, `python3 <skills>/delivery-core/scripts/sliceloop.py stop --reason <reason> --record-node <node> <store flags>`
records why, with a reason from the table below.
When a slice's worker is done, `python3 <skills>/delivery-core/scripts/sliceloop.py tokens --worktree <its worktree> --record-node <slice node> <store flags>` records its token totals (Claude Code sessions only).
`python3 <skills>/delivery-core/scripts/sliceloop.py report --repo . --default <default branch> --run-node <run node> <store flags>`
prints each slice's lead time to merge (first commit to its merge into the default branch, `unknown` when git cannot
show it) and the share of stopped slices that ended `stopped-gate` or `stopped-budget`. It also prints first pass
(merged with no attempt and no amendment), seconds to accepted, rework reasons and review outcomes. Pass `--amended`
to `merge` when you fixed or widened the slice yourself. These are the measures to act on. Record cost, how often the
requester had to step in, requests for context, test tampering and escaped defects as they happen, but set no target
on them.

### 5. Settle it

Use only your own gate runs, never the worker's word.

1. The gates compare the oracle with its hash file. A changed oracle fails the slice.
2. `python3 <skills>/delivery-core/scripts/sliceloop.py gates --repo <worktree> --tier <1|2|3> --base <slice base commit> --declare <exact files> --oracle "<command>" --frozen <hash file> [--mutation "<command>"] [--waivers <file>] [--model-check "<command>"]`.
   With no failing test to freeze, such as a pure refactor, give `--no-freeze "<reason>"` instead of `--frozen`.
   It checks the frozen oracle, scope, size, the oracle and mutation, in that order, and stops at the first failure. Read `ok` from its
   output: a gate that did not run has not passed.
   The mutation command mutates only the changed lines and prints, as its last line,
   `{"mutants": N, "survived": [{"id", "file", "line"}], "not_mutated": [<changed files>]}`. Exit 0 without that
   line fails. Each survivor is killed by a test or waived in the `--waivers` file (`[{"id", "reason"}]`, kept in
   `specs/<feature>/`). Zero mutants passes only when every changed file is listed in `not_mutated`, as for a
   language with no mutation tool. A change to concurrent state or a protocol may add `--model-check`: it is an
   extra gate and never replaces `--mutation`. Write its property from the requirement, not from the code.
3. At tiers 2 and 3, review in a throwaway checkout: `python3 <skills>/delivery-core/scripts/sliceloop.py review-setup --repo . --commit <slice branch>`
   prints its folder. Have the reviewer run `review-code` there, with Edit and Write denied where the host allows it.
   Then `python3 <skills>/delivery-core/scripts/sliceloop.py review-check --repo . --dir <folder>`: exit 1 means the
   reviewer changed something, so discard its findings and review again with a new agent. This detects changes to the
   checkout; it is not a sandbox. Attach the findings to the merge packet. Record what became
   of each: `python3 <skills>/delivery-core/scripts/sliceloop.py review --finding <id> --outcome <changed|rejected|deferred> --record-node <slice node> <store flags>`.
4. On a failure, `python3 <skills>/delivery-core/scripts/sliceloop.py attempt --state specs/<feature>/attempts.json --failure "<what failed>" --reason <brief-incomplete|worker-error|spec-gap|test-wrong|environment>`
   and give the failure to the worker, as your skill says. Exit 1 means the budget of 3 attempts is spent: stop with
   `stopped-budget`.
5. Rebase the branch on the current integration head, run the gates again, then
   `python3 <skills>/delivery-core/scripts/sliceloop.py merge --repo . --branch <branch> --into integration/<feature>`.
   It refuses the default branch (exit 2).

**Conflicts** are resolved by the orchestrator: a list file takes the union of both sides, lock files are regenerated
with the install command, and the gates run again. **Scope amendments:** a worker may change an undeclared file only when
its own check requires it; add the path to the declared list, give the reason in the commit, record it, and gate again.
**Size exceptions:** only a generated file or an undetected rename may pass with `--limit N`; record the cause. A
hand-written change that could be split is split.

### 6. Done

Write the merge packet: oracle first, then gate results, review findings, attempts, every waived mutant with its
reason, and what was not checked, including each file in `not_mutated`. (Prose: no
script checks the packet.) Stop with `done-local`. The merge to the default branch is the human's. Mark the item done only
when that merge is observed.

## Stop reasons

| Reason | Meaning |
|---|---|
| `done-local` | every slice is merged into `integration/<feature>`; the final merge is still open |
| `stopped-human` | a human-only item is waiting |
| `stopped-refused` | intake refused the prompt (a study, or not a task) |
| `stopped-unfinished` | the frame could not be completed, or the step cap was reached |
| `stopped-budget` | a slice spent its attempts |
| `stopped-gate` | a gate failed and was not fixed in budget |
| `stopped-merge` | a conflict could not be resolved with its gates passing |
| `stopped-no-protocol` | a worker ended without its final line, after one reminder |
| `stopped-limit` | the account's usage limit was reached |
| `stopped-time` | a slice passed its wall-time limit |

## Never

- Start a study, or ask a human to commission one unprompted.
- Confirm a tier 3 frame, or merge to the default branch.
- Count a gate that did not run as a pass.
- Let a worker edit an oracle after red.
- Print or log key files.

## Record

Each decision is noted on the item with its source: `rule`, `gate`, `orchestrator` or `human`. An answer taken from a
recommendation carries the flag `proceeding on recommendation`.

## Not built yet

Nothing starts a delivery automatically. Waiting with a deadline and stopping a run are not built, so a run stops on its
budget, its step cap or a refusal. No script checks that the oracle writer was a different agent.
There is no cost ceiling. Wall time is limited only when `attempt` is given `--wall-limit <seconds>` with the record
flags: it is checked between attempts, exits 1 with `stopped-time`, and does not interrupt a running attempt.

## Oracle

`--oracle`, `--mutation` and `--model-check` commands run without a shell. They are split into arguments, so pipes, `&&`, `$()` and
redirects do not work in them; put such a check in a script and name the script.

`scripts/test-wiring.sh` runs every command written above. `test-drive.sh`, `test-slice.sh` and `test-intake.sh` cover
the code.

## Store

The frame, the attempts and the merge packet are files in the repo (`specs/<feature>/`), and they are the run's state. The item's status and merge result go to the tracker through the store. The shared rule is [../store-contract/references/store-rules.md](../store-contract/references/store-rules.md).

Boundary check, run before the feature is reported done: `bun <skills>/store-contract/scripts/check-boundary.ts --skill delivery-core --feature-dir specs/<feature>`.

To check the Done rule and the tracker record too, add the state and the item: `--state done --branch <feature branch> --default <default branch> --repo .`, and `--item <node id> --store itsaplan --project <key> --base <url> --key-file <path>` (or `--store files --store-dir <folder>`). Done needs the feature branch merged into the default branch, and an item needs an Oracle note; a Done note needs a Merged note.

Vocabulary: a state is one of `backlog`, `todo`, `in-progress`, `done`, `canceled`, and a label is one listed in [store-contract section 6](../store-contract/references/store-contract.md#6-statuses-and-the-label-vocabulary). Check a state before reporting it: `bun <skills>/store-contract/scripts/check-boundary.ts ... --state <state>` refuses one outside the vocabulary.
