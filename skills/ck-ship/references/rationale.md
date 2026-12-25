# ck-ship: rationale and history

Read this when changing `SKILL.md`. It is not needed to run a change. Keys such as `[S1]` are in
[`evidence.md`](evidence.md).

## The name

This skill was called land before. Claude Code reserves `ship`, `ship-local` and `steward` and will not load a user skill by
those names where its bundled `/ship` exists, and this stack prefixes its own skills with `ck-`. A rename costs
nothing, and a reserved name fails silently.

## What each layer has been measured to do

| Layer | Measured | Do this |
|---|---|---|
| Test-driven development | 40% to 90% fewer pre-release defects for 15% to 35% more initial time [S27] | Write the failing check first |
| Mutation | Finds weakened assertions [S3]; not a proof of correctness [S4] | Keep as the gate on *tests* |
| Lightweight formal methods | 16 issues kept out of production in one storage node [S28] | Concurrent and crash-sensitive code |
| Deterministic simulation | Blind to performance problems [S30] | Only for stateful subsystems |
| Static types | TypeScript projects had over 60% higher bug-fix commit ratios than JavaScript ones [S29], a correlation | Do not sell types as the fix |
| Fast CI | A 13% faster build led to about one more build a week [S25]; restarted builds took median merge time from 16h to 48h [S26] | Fix the loop before adding layers |

An earlier version of this table put the test-driven development figure against integration and end-to-end tests,
and ranked them first on it. The source measured test-driven development, so the ranking is gone.

## What this trades away

- **A separate ambiguity review, not ambiguity detection.** Step 3 finds ambiguity while the oracle is written. A
  standalone reading pass would add less than it sounds: one inspection found about 35% of injected faults, and no
  team of 19 reached 60% [S23]. A large study of 171 projects found no delayed-issue effect [S24], so do not repeat
  the 1:10 or 1:100 cost-of-change figures as settled.
- **That does not hold where a defect cannot be absorbed.** Tier 3 exists for that case.
- **More machinery than "just build it".** A mutation run is one CI job.
- **The binding-constraint claim is the weakest link.** That review is the bottleneck is assumed more than measured.
  If agent code turns out to be cheaper to review, this workflow is over-built, and the audit in step 8 is how you
  would find out.

## Eval this skill before trusting it

A rule or skill is unverified until something measures that it changes outcomes.

**Minimal viable eval:** 20 cases mined from this skill's own past failures — ten that should fire
and ten that should not; one binary verdict each; a swap-checked judge calibrated to ≥90% agreement
on hand-labelled cases first; a paired comparison against the previous version, not an absolute
score. Ship if the discordant cases favour the new version and no should-not-fire case regresses.

**Keep the grader out of the agent's view.** In one study, reward hacking was far more common on the tasks whose
scoring function the model could see, 30.4% of runs against 0.7% [S21].

**The honest limit:** an eval score is a check on the skill, not a prediction of the product's defect rate.

**The harness is shipped and fallible.** `scripts/eval_skill.py` implements the above. Run `--self-test` before
trusting any result, and treat a "do not ship" at low case count as the harness working, not failing.

### What building the harness found

Building `scripts/eval_skill.py` found three defects that a reading would not have: assertions passing on a table row
rather than on guidance; a `must_not` assertion firing on the anti-pattern table that forbids the practice; and a
case-sensitive regex missing a capitalised list item. Each would have graded the skill green while it was wrong.
