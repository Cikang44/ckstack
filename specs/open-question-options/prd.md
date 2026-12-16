# PRD: open questions come with options and a recommendation

Status: decisions made by the owner on 2026-12-16 (see Open decisions). First slice in progress.

## Problem

When the software factory reaches a question it cannot answer itself, it stops and hands the
question to a person as a bare question. The person must work out the options, find the trade-offs
and decide which to take before the run can move, and the factory never offers a view. The same
pattern appears in four places: the open decisions of a tier-3 spec, the human asks of the delivery
skills (tier confirmation, an unclear prompt), the open questions at the end of an evidence study,
and the study requests the router refers to a human.

A competent reader can restate this without listing features: a stopped run should tell its owner
what it would do and why, so that answering is a choice among proposals, not a piece of research.

## Who has it

The owner of a factory run (today, one operator) who answers the questions. The cost falls on them
as delay: each question sends them back to reconstruct context the factory already had.

## Success measures

1. **Recommendation coverage (checkable at MVP).** Share of open questions raised by the factory's
   artefacts that carry at least two options and one recommended option with a reason. Baseline: 0%
   by construction, since no artefact has a recommendation field today. Bands: 80% passable,
   95% good, 100% excellent. Observation: the chain validator and a count over each run's
   open-question items, after each run.
2. **Time to answer.** Median time from a question being raised to its owner answering it. Baseline:
   not measured; the first run records it. Bands to be set after one baseline run. Observation: the
   run's own timestamps.
3. **Counter-measure with a floor.** No human-only item is resolved by the factory, and no question in an
   interactive run is resolved without its person's answer. Floor: zero. In auto and orchestrated runs,
   every resolution taken from a recommendation carries the flag, so it can be found and overridden.
   Observation: the run record, counted after each run.

## Non-goals

- **Excluded:** the factory deciding tier, approving a default-branch merge, or commissioning a study.
  **Reason:** the factory's own rules make these human-only. **Would return if:** the owner delegates a
  class of them in writing.
- **Excluded:** changing how evidence is graded or how a study is run.
  **Reason:** this PRD changes how questions are presented, not how evidence is produced.
  **Would return if:** a study's grading is shown to mislead the owner's answers.
- **Excluded:** a human-only item proceeding on a recommendation, in any mode.
  **Reason:** the factory's rules make these human-only; this is measure 3's floor. **Would return if:**
  the owner delegates a class of them in writing.

## Tier and paths

Proposed tier: **2** (batched). It changes shared skill prose and one validator check, with no
payment, auth or migration path. Paths: `skills/prd-to-spec/SKILL.md`, `skills/prd-pipeline/SKILL.md`,
`skills/prd-pipeline/scripts/chain.py`, `skills/prd-authoring/SKILL.md`, `skills/ck-deliver/SKILL.md`,
`skills/auto-deliver/SKILL.md`, `skills/factory-router/SKILL.md`, `skills/evidence-study/SKILL.md`.

## Invariants

- In an interactive run, a recommendation is a proposal the person accepts or overrides, and it is not
  recorded as the answer until they give it. In an auto or orchestrated run, it is recorded as the
  answer with the flag, and the owner can override it.
- The owner's answer is recorded with its source, as the delivery skills already record decisions.
- The shape of an option (its label, its trade-off, its cost) is the same in every artefact that
  raises a question.

## Open decisions

**DEC-A. Does a recommendation unblock a non-blocking question on its own?**
Options:
- (a) No: every question waits for its owner.
- (b) Yes for non-blocking questions only, flagged as "proceeding on recommendation"; blocking
  questions still wait.
- (c) Yes for every question after a timeout.

**Decided, clarified by the owner on 2026-12-16:** a question proceeds on its recommendation when the run
is an auto-deliver run or another agent orchestrates it. The recommendation is then recorded as the
answer with the flag "proceeding on recommendation", and the owner can override it afterwards. In an
interactive run with a person present, the question waits for that person's answer.

This supersedes the "blocking questions still wait" wording of option (b). The owner's clarification
applies to all open questions in auto and orchestrated runs, blocking or not, except the human-only items
(tier confirmation, default-branch merge, study commission, changes to a skill or its gates), which
never proceed on a recommendation in any mode. Option (c), a timeout, is still rejected.
Owner: jingglang. Disposition: human.

**DEC-B. Where do recommendations appear?**
Options:
- (a) Only in the tier-3 spec's open decisions.
- (b) In every artefact that raises a question: the spec, the delivery skills' asks, study open
  questions, and router study requests.
- (c) Only in the delivery skills' asks.

**Decided: (b).** Owner chose every artefact that raises a question, on 2026-12-16. The same question
reaches the owner through several skills, and an owner who meets a recommendation in one and a bare
question in another learns to distrust both. Owner: jingglang. Disposition: human.

**DEC-C. Which tier carries this change?**
Options:
- (a) Tier 2: ship through `ck-ship` with this PRD as the framed intent.
- (b) Tier 3: run the full chain, `prd-to-spec` onward.

**Decided: tiers 2 and 3.** Owner answered "tier 2 and 3" on 2026-12-16: the recommendation applies to
open questions in runs of both tiers. This change is shipped at tier 2, as recommended: it touches
shared prose and one validator check, not a payment, auth or migration path. Note that `prd-authoring`
says tiers 1 and 2 do not get a PRD; this document is the framed intent for that tier-2 change, an
exception to that rule. Owner: jingglang. Disposition: human.

## First slice

The smallest change that makes the rule enforceable: the open-decision format in
`skills/prd-pipeline/scripts/chain.py` gains a required `recommend:` line naming one option, and the
`spec` check fails when it is missing or names no listed option. Everything else follows from that.

## Handoff

This change ships at tier 2, so the PRD goes to `ck-ship` as the framed issue. The `prd-to-spec` answers
below apply to any tier-3 feature that later relies on this rule: the constraint is measure 3's floor
(a constraint, so `human-verified`). All three open decisions are now decided, so none blocks the handoff.
