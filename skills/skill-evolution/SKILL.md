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

## Phase 1 — Gather facts

Facts come from three sources only:

1. **Measured runs** — routing logs, eval rows, oracle output. Prefer these.
2. **Transcripts** of real sessions where the skill fired or should have fired.
3. **Cited sources** — documents, repositories. If you need new external retrieval, stop and run
   `evidence-study`; do not improvise a search here.

Each fact is one line in `evolution/<skill>/facts.md`:

```
SE<n>.<m> | claim | source (file path or the measured command) | grade | date
```

- **Grade:** `measured` (you or a tool counted it), `reported` (someone said so, with a source),
  or `inferred` (follows from other facts; cite them).
- **Count failures, do not describe them.** "24 of 30 runs routed" is a fact. "It often misses" is not.
- **Record the denominator.** A rate without its n is not a fact.
- **Check the instrument first.** If a run errored, the row is not a result. Look at `is_error` and
  the error field before reading a zero as "did not fire".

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
- **Write `proposal.md` before testing.** The test set is frozen at the same time.

A proposed edit is never applied to a skill in this phase. It is a proposal.

## Phase 3 — Test

Pre-register the test before the edit exists:

- **Sets.** A should-trigger set, a near-miss set (prompts that sound like the skill but belong to
  another one), and a none set (prompts that belong to no skill). Freeze them in the repo, with the
  date and a hash, before the baseline run.
- **Baseline.** Run the current skill on all three sets.
- **After.** Run the edited skill on the same sets, under the same harness and configuration.
- **Model and effort.** Every test run uses **haiku at high effort** for this work (the owner's
  instruction). Record `model` and `effort` on every row. No other model is used for tests.
- **Pairing.** Compare each prompt before and after. Count the discordant prompts, both ways.

**Decision rule.** Accept the edit only if all three hold:

1. the target metric improves, or holds with a stated reason;
2. no near-miss or none prompt newly routes to the skill (zero new misroutes);
3. no run errored, and no zero was read as a pass.

Report n, the discordant counts and the interval. Do not claim an effect without the paired
comparison. Record the result as new facts in `facts.md`, so the next cycle starts from them.

Do not tune the sets after seeing results. If a set is wrong, freeze a new one and say so.

## Phase 4 — Land

Open a framed ck-ship issue (or ck-deliver, for a task the factory can run) with:

- the fact IDs, the proposal, the test result and its n;
- the rollback, which is the previous file in git;
- the tier, by blast radius.

The owner approves the edit before it is merged. The skill that wrote the edit does not merge it.

## Never

- Edit a skill inside a plugin cache or an installed copy. Edit the source repo.
- Count an errored run as a pass, or a missing row as a non-trigger.
- Test with a model other than haiku, at high effort, for this work.
- Change the sets after the baseline has run.
- Stack two edits in one cycle.

## Output

`evolution/<skill>/facts.md`, `proposal.md`, the test result with its n and discordant counts, and the
framed issue. A cycle that ends in "rejected, the facts do not support it" is a complete cycle.
