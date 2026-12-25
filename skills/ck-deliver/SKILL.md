---
name: ck-deliver
description: Carry one request from a plain prompt to a finished, locally merged change with few human touches. Classifies the prompt, checks the frame, drives the factory router, runs the slice loop with a retry budget, and stops at the points that need a human. Use when a task should run end to end rather than step by step. A question or a study request is not a task.
---

# ck-deliver

`<skills>` is the folder that holds the skills: the parent of this skill's base directory (`skills/` inside ckstack). Run commands from the project's root.

The hands-off workflow. It connects pieces that already exist and adds no judgement of its own: the
router (`factory-router`) decides the next stage, the oracle and the gates decide whether a change
passes, and you do the creative work between them. The plan is `plans/deliver-skill-plan.md`.

Scripts: `<skills>/ck-deliver/scripts/`.

## The procedure

1. **Intake.** `python3 <skills>/ck-deliver/scripts/intake.py classify "<prompt>"`.
   - `task`: go on.
   - `question`: answer it on the item (the `ask` or `research` command, factory-router, Run rules). Do not deliver it.
   - `study`: ask a human. Never start a study from here.
   - `unclear`: ask the requester one question.
2. **Frame.** Draft the frame in a file: requirement id, problem, non-goals, one success measure, blast
   radius naming a tier from 1 to 3. Then `python3 <skills>/ck-deliver/scripts/intake.py frame <file>`.
   Everything except `Tier confirmed by:` is yours to write. Ask a human to confirm the tier and to write
   that line. Exit 1 means the frame is not finished.
3. **Drive.** `python3 <skills>/ck-deliver/scripts/drive.py --tier <1|2|3> specs/<feature>` is a dry run: it
   names the next step and runs nothing. Act on its status, then run it again. It keeps no state; the
   artefacts are the state.
4. **Slice loop**, for tier 1 and 2, and for each task at tier 3, one slice at a time (under ~400 lines):
   1. Write the oracle before any code, and put it first in the merge packet.
   2. `python3 <skills>/ck-deliver/scripts/sliceloop.py red --repo . --oracle "<command>"` must exit 0. Exit 1
      means the oracle already passes, so the slice is not ready. Exit 2 means the oracle did not run (a missing
      command or script), which is not a failing test: fix the oracle. (A pure refactor has no failing test; say so.)
   3. Make the change.
   4. `python3 <skills>/ck-deliver/scripts/sliceloop.py gates --repo . --base <commit> --declare a,b --oracle "<command>" [--mutation "<command>"]`.
      It checks scope, size, the oracle and mutation, in that order, and stops at the first failure.
   5. On a failure, `python3 <skills>/ck-deliver/scripts/sliceloop.py attempt --state <feature>/attempts.json --failure "<what failed>"`,
      then fix and go to step 4. Exit 1 means the budget of 3 is spent: stop and escalate with the reasons.
5. **Merge packet.** Oracle first, then the gate results, the attempts, and what was not checked.
   (Prose: no script checks the packet.)
6. **Merge locally.** `python3 <skills>/ck-deliver/scripts/sliceloop.py merge --repo . --branch <branch> --into <integration branch>`.
   It refuses the default branch (exit 2). The final merge to the default branch is a human decision.
7. **Done.** Mark the item done only when the final merge is observed.

## What the driver says

| status | meaning | what you do |
|---|---|---|
| `ask` | the router needs a human answer | post the question with its options and recommendation, then apply the open-question rule below |
| `stop` | the state cannot be trusted | report the reason, repair the artefact, run again |
| `needs-human` | the next skill is `spec-evolution` | a human approves the change before it runs |
| `handoff` | the next skill is the slice loop | go to step 4 |
| `pending-invoke` | the next skill is named in the last step | load that skill and follow it, then run again |
| `no-progress` | an invoked skill left the router at the same step | stop and report; do not loop |
| `max-steps` | the step cap was reached | stop and report |

## Open questions: options and recommendation

Every open question this skill raises carries at least two options and one recommended option with a reason. That includes an `ask` from the driver, an `unclear` intake question, and a tier confirmation.

In an auto-deliver or orchestrated run, a question that is not human-only proceeds on its recommendation, and the item records it as "proceeding on recommendation". Human-only items stop in any mode and never proceed on a recommendation. The human-only items are tier confirmation, the final merge to the default branch, a study commission, and any change to a skill or its gates.

## Deliberate departures from `ck-ship`

These are the owner's decisions, and they belong here, not in `ck-ship`.

- **An agent merges, locally.** `ck-ship` says no agent merges. Here the agent merges a slice into a local
  integration branch, and a human decides the final merge to the default branch. The script refuses
  the default branch.
- **The agent writes the oracle.** `ck-ship` says the author of the code must not author its oracle. Here it
  does, at every tier, so the reader of the merge packet is the only independent check. Read the oracle first.
  At tier 3 there is no second approval from a reviewer or a second human: the gates and the merge packet are the
  approval. The final merge to the default branch stays with the human at every tier (owner decision, auto-deliver
  cycle 1, APIPE-331).

## Never

- Start a study skill. A study is an `ask`.
- Pick the tier. A human confirms it.
- Count a gate that did not run as a pass.

## Not built yet

Nothing calls this skill automatically. The runtime pieces (waiting with a deadline, stopping a run) are
not built, so a run is not stopped by this skill; it stops when the retry budget is spent. There is no
cost ceiling, because none has been set. The slice loop is `ck-ship` at tier 1 and 2 and `tasks-to-mvp` at tier 3.

## Oracle

`--oracle` and `--mutation` commands run without a shell. They are split into arguments, so pipes,
`&&`, `$()` and redirects do not work in them; put such a check in a script and name the script.

`scripts/test-wiring.sh` runs every command written above. `test-drive.sh`, `test-slice.sh` and
`test-intake.sh` cover the code.

## Store

The frame, the attempts and the merge packet are files in the repo (`specs/<feature>/`), and they are the driver's state. The item's status and merge result go to the tracker through the store. The shared rule is [../store-contract/references/store-rules.md](../store-contract/references/store-rules.md).

Boundary check, run before the feature is reported done: `bun <skills>/store-contract/scripts/check-boundary.ts --skill ck-deliver --feature-dir specs/<feature>`.

To check the Done rule and the tracker record too, add the state and the item: `--state done --branch <feature branch> --default <default branch> --repo .`, and `--item <node id> --store itsaplan --project <key> --base <url> --key-file <path>` (or `--store files --store-dir <folder>`). Done needs the feature branch merged into the default branch, and an item needs an Oracle note; a Done note needs a Merged note.

Vocabulary: a state is one of `backlog`, `todo`, `in-progress`, `done`, `canceled`, and a label is one listed in [store-contract section 6](../store-contract/references/store-contract.md#6-statuses-and-the-label-vocabulary). Check a state before reporting it: `bun <skills>/store-contract/scripts/check-boundary.ts ... --state <state>` refuses one outside the vocabulary.
