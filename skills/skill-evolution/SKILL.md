---
name: skill-evolution
description: Change an existing skill through evidence. Gather counted facts about how the skill actually behaves, synthesize one proposed edit from those facts, and test the edit on a pre-registered set before anything lands. Use when a skill misroutes or underperforms, or when someone proposes a change to a skill's wording or procedure. Not for writing a new skill from scratch, amending a requirement (spec-evolution), or judging a finished study (study-review).
---

# Skill evolution

A skill changes only when a fact says it should, and it changes only if a test on data fixed in
advance shows the change helps. Four phases, in order: gather, synthesize, test, land.

**Ends with:** a proposed edit that cites its facts, a paired test result on a pre-registered set,
and a framed issue that a human approves before the edit lands in the repo.

## The one rule

**No edit without a fact it moves.** An edit that cannot name the measured failure it addresses is a
taste change. Record it as a proposal with no evidence, and do not test it as if it were a fix.

## Where the evidence lives

Evidence goes to the **project's study store**, through its store contract. The contract is
`../store-contract/references/store-contract.md`. This skill does not choose a store. On this project the
store is itsaplan, which is the contract's default. A directory store is used only when the project
opts in with `--store files --store-dir <dir>`.

Each evolution cycle is a **work item** (an issue), titled `[EVOLVE] <skill> — cycle <n>`. It is a
child of the skill's own work item, and it carries the labels `evolve` and `evolve:<skill>`.

| Evidence | Store object |
|---|---|
| The cycle | a work item with labels `evolve` and `evolve:<skill>`; column Todo while open, Done when the cycle ends |
| Each fact | a child work item of the cycle, titled `SE<n>.<m> — claim`, labels `evolve-fact` and `evolve:<skill>`; Done once measured, Backlog while unmeasured |
| Proposal | a document, written before the test; its version is recorded |
| Frozen test sets | a document, with its date and hash |
| Baseline and after results | comments on the cycle, each citing the set's version |
| The change itself | the framed issue (phase 4) |

Filter all facts with the label `evolve-fact`, and one skill's facts with `evolve:<skill>`. A fact that
is later corrected gets a comment on it that names the fact that replaces it; the original is not edited.

**Why work items and not notes.** The tracker can filter work items by label (`list_issues`), but
through MCP it cannot filter notes at all. The contract treats facts as notes, so this is a deliberate
exception to the evidence-study contract. The deferred store-integration study (APIPE-243) decides
whether the exception becomes the rule.

## Phase 1 — Gather facts

Facts come from three sources only:

1. **Measured runs** — routing logs, eval rows, oracle output. Prefer these.
2. **Transcripts** of real sessions where the skill fired or should have fired.
3. **Cited sources** — documents, repositories. If you need new external retrieval, stop and run
   `evidence-study`; do not improvise a search here.

Each fact is a child work item of its cycle, labelled `evolve-fact`. Its title begins with the ID, and
its description gives the source and the grade:

```
SE<n>.<m> — claim
Source: file path or the measured command. Grade: measured | reported | inferred. Model: <model>. Date.
```

- **Grade:** `measured` (you or a tool counted it), `reported` (someone said so, with a source),
  or `inferred` (follows from other facts; cite them).
- **Count failures, do not describe them.** "24 of 30 runs routed" is a fact. "It often misses" is not.
- **Record the denominator.** A rate without its n is not a fact.
- **Check the instrument first.** If a run errored, the row is not a result. Look at `is_error` and
  the error field before reading a zero as "did not fire".

**Classify each failure before counting it.** Use one class per failure:

- `wrong-skill` — another skill fired first;
- `none` — no skill fired, and one should have;
- `tool-choice` — the model reached for another tool first (`Bash`, `Grep`, `Glob`) and never called
  the Skill tool;
- `error` — the run did not finish.

The class decides the fix. A description edit can move `wrong-skill` and `none`. It does not move
`tool-choice`, which is a habit of reading directly. Name the class before proposing an edit.

**Same model.** A fact that justifies an edit must come from the model the test will use. A count taken
on another model describes that model. On the second cycle, opus found 11 of 150 false fires for
`ck-deliver`, and haiku found 1 to 3 of 150. Before proposing an edit, re-measure the baseline on the
test model.

**Stop gathering** when the top failure class is counted and the next fact would not change the
edit you would propose.

## Phase 2 — Synthesize one change

- **One edit per cycle.** Two changes at once cannot be credited or blamed.
- **Each edit cites the fact IDs it addresses** and states three things before any test runs:
  1. the metric it should move, and the direction;
  2. what result would show it did not work;
  3. the neighbours it could take traffic from (for a description change, the near-miss prompts of
     the skills beside it).
- **Prefer the smallest wording change** that the facts support.
- **Write the proposal as a store document before testing,** and record its version. The test set is
  frozen at the same time.

A proposed edit is never applied to a skill in this phase. It is a proposal.

## Phase 3 — Test

Pre-register the test before the edit exists:

- **Sets.** A should-trigger set, a near-miss set (prompts that sound like the skill but belong to
  another one), and a none set (prompts that belong to no skill). Freeze them as a store document,
  with the date, the sha256 of the set file, and the harness commit, before the baseline run.
- **Baseline.** Run the current skill on all three sets.
- **Control.** Run the unchanged configuration a second time on the same sets. The prompts whose
  result changed between the two unchanged passes are the **noise floor**. A difference between
  baseline and after counts only if it is larger than the floor.
- **Runs per prompt.** At least three runs per prompt on haiku. A single run cannot grade a misroute.
- **After.** Run the edited skill on the same sets, under the same harness and configuration.
- **Model and effort.** Every test run uses **haiku at high effort** for this work (the owner's
  instruction). Record `model` and `effort` on every row. No other model is used for tests.
- **Pairing.** Compare each prompt before and after. Count the discordant prompts, both ways.

**Decision rule.** Accept the edit only if all three hold:

1. the target metric improves beyond the noise floor, or holds with a stated reason;
2. no near-miss or none prompt newly routes to the skill beyond what the control shows;
3. no run errored, and no zero was read as a pass.

Report n, the discordant counts and the interval. Do not claim an effect without the paired
comparison. Record the result as new facts (child work items of the cycle), so the next cycle starts from them.

Do not tune the sets after seeing results. If a set is wrong, freeze a new one and say so.

## Phase 4 — Land

Open a framed ck-ship issue (or ck-deliver, for a task the factory can run) with:

- the fact IDs, the proposal, the test result and its n;
- the rollback, which is the previous file in git;
- the tier, by blast radius.

The owner approves the edit before it is merged. The skill that wrote the edit does not merge it.

**Trust the method only after two cycles,** the second on a different skill. Until then, a cycle is a
test of the method, and its result is recorded as that, not as a proven change.

## Never

- Edit a skill inside a plugin cache or an installed copy. Edit the source repo.
- Keep evidence only in local files when the project has a study store. Files are the store only
  when the project opted in.
- Record a fact as a note. Facts are work items, so they can be filtered by label.
- Use a store other than the project's. Read the store the project uses; do not assume one.
- Count an errored run as a pass, or a missing row as a non-trigger.
- Test with a model other than haiku, at high effort, for this work.
- Change the sets after the baseline has run.
- Stack two edits in one cycle.

## Output

The `[EVOLVE]` cycle work item in the project's tracker, with its fact work items, the proposal document,
the frozen set document, the test results with n and discordant counts as comments, and the framed issue. A cycle that ends in
"rejected, the facts do not support it" is a complete cycle.
