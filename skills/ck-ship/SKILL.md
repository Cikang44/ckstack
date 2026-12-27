---
name: ck-ship
description: Take one change from a framed issue to a merged, oracle-verified commit in hours — the default workflow for shipping product work. Gates on a declared oracle and no unexplained surviving mutant on the changed lines, bounds the batch, and escalates a tier by blast radius.
user-invocable: true
---

# ck-ship

`<skills>` is the folder that holds the skills: the parent of this skill's base directory (`skills/` inside ckstack). Run commands from the project's root.

The default workflow. One change, one batch, one oracle, merged in hours — not a cascade of
documents, and not a free-for-all.

**Ends with:** a merged commit whose declared oracle passes, no unexplained surviving mutant on the changed
lines, and a batch small enough that a human actually read it.

## The one rule

**A gate is a calibrated detector, not a verdict. Measure it, tune it per context, or drop it.**

A gate that has never been measured is a ritual, and a ritual at volume gets switched off. Verification costs human
hours, so do not answer agent volume by reviewing harder: bound the batch, declare an oracle, and move the decidable
part into tooling.

A key such as `[S1]` names a source in [`references/evidence.md`](references/evidence.md). Why the workflow is shaped
this way, and what it trades away, is in [`references/rationale.md`](references/rationale.md).

## The loop

```
frame → slice → declare oracle → execute (monitored) → oracle gate → bounded review → merge (done) → sample monthly
```

Eight steps, the last of which runs on a schedule rather than per change. If you are doing more
than eight, you are in the wrong tier (see below).

## 1 — Frame

Minutes, in the issue. Five things:

- **Requirement id** — the `FR-NNN` this change satisfies. Every tier keeps it: the oracle names
  it, and the tracker item carries it, so the change stays traceable.
- **Problem** — whose, and what breaks today.
- **Non-goals** — what this change explicitly will not do. If this line is empty, the frame is
  not finished; it is the single line that stops scope creep.
- **One success measure** — something checkable at ship time, not a forecast.
- **Blast radius** — which tier this change belongs to (next section).

Do not write a requirements document here. A Shape Up pitch is the nearest published form of thin planning, with
five ingredients of its own [S22]; these five are this stack's.

## Tiers — chosen by blast radius, not preference

| Tier | Cadence | Change lands in | Artefacts | Gate |
|---|---|---|---|---|
| **1. Continuous** | hours | product code, tests, docs | issue, carrying its `FR-NNN` id | oracle |
| **2. Batched** | days | shared libraries, config, schema-adjacent | issue + one-paragraph spec, carrying its `FR-NNN` id | oracle + mutation + agent review |
| **3. Staged** | weeks | payments, auth, migrations, anything a regulator reads | full spec/plan, staged cascade | oracle + mutation + agent review + your merge |

Move up a tier by **blast radius**, never by ambition. Tier 3 is the `prd-pipeline` skills; use
them there — for a payment path, the ceremony is correct.

The tier follows from the blast radius. Take the highest that applies: **tier 3** for bulk writes to a store, a
migration, or a payment or auth path; **tier 2** for a new module or a change with callers outside it; **tier 1**
otherwise. An agent may confirm tiers 1 and 2 and records the trigger. A human confirms tier 3.

## 2 — Slice to a batch

One change a reviewer can read in one sitting: **under ~400 changed lines** [S13], and preferably under a day's work.

The batch is the control, not the gate. A long-lived branch also deters refactoring [S14]. If the slice will not
fit, split it; do not review harder.

## 3 — Declare the oracle before writing code

Name the check that will prove this change, in the issue, before execution.

If you cannot name one, **the slice is not ready**. This is the step that replaces the old
"write acceptance criteria" ceremony, and it is stricter, not looser.

### Selecting the oracle, rather than guessing

Walk this in order and stop at the first match. The left column is something you can observe
about the change; the right is the oracle it licenses.

| Observe this | Oracle | Strength |
|---|---|---|
| The touched code already has a test that would go red | **Existing assertion** | Strongest, free |
| The issue names a failing input or a user-visible outcome | **Issue-derived assertion** — must fail before, pass after | Strong |
| A correct reference implementation exists (old path, another service, the spec) | **Differential / golden master** | Strong, but record trial counts |
| Output is hard to state but a relation between runs is nameable | **Metamorphic relation** — e.g. pop undoes push | A few diverse relations detected about as much as a full oracle [S5] |
| Only an invariant or range is knowable (`result ∈ [-1,1]`, `balance ≥ 0`) | **Partial oracle / contract** | Weak alone, cheap |
| The change is a pure refactor with unchanged behaviour | **Behaviour-preserving**: existing suite green + diff scope | Depends entirely on the existing suite |
| An invariant is nameable and the property is the document | **Property-based** | Strong for that property |
| None of the above | **The slice is not ready** | — |

Two rules that come from measurement, not taste:

- **Check partial state, not all of it** [S6]. A cheap oracle over an invariant is legitimate; do not gold-plate it.
- **If only runtime exceptions are checked, you have no oracle** [S6]. "It didn't crash" does not reveal failures.

### When no oracle family fits locally

If the repo has no precedent for the oracle you need — no property tests, no golden harness, no
differential rig — that is a **team capability decision, not a slice decision**. It is also the one
place an evidence study is justified: the question is which oracle family to adopt, it lives
outside your repo, and being wrong costs weeks of harness work.

Do not commission a study to answer *"what is the oracle for this change?"*. That is a code-reading
question: read the tests, read the issue, name what would break. A study takes longer than the
slice.

### Do not let the agent grade its own oracle

An oracle proposed by the same agent that writes the code is a pseudo-oracle: it can be wrong in
the same direction as the code. The independent check is that **you** can state the expected
outcome before seeing the implementation. If the agent supplies both the change and the check that
it passes, you have verified nothing.

So at tiers 2 and 3 **a separate agent writes the oracle**. At tier 1 the author of the change may write it, after it
is shown to fail before the change, and whoever merges reads it first. At every tier the oracle is not edited once it
has failed.

**This step is also your ambiguity review.** Writing the check surfaces ambiguity: formalising one automotive
feature's requirements found flaws in 20 of 41 [S7], and reading requirements by writing test cases found 1.44 to
1.55 times the major faults that a checklist did [S8].

**If the requirement is ambiguous, the oracle will not compile.** That is the signal. When you
cannot write the assertion, the ambiguity is in the requirement, not in the test — stop and
resolve it with whoever owns the intent. That is the moment this workflow catches what a spec
review would have caught, and it costs minutes because you are already holding the requirement.

## 4 — Execute with in-trajectory monitoring

Not a final cleanup alone. Cleanup triggered by a monitor during the run cut slop most, and cost about 25% less than
the best fixed schedule [S9].

Monitor three static metrics on the diff as it grows:

- **code volume** (added lines beyond what the oracle demands),
- **cognitive complexity**,
- **maintainability remediation effort**.

A rising delta is the signal. The metrics are defined; use a tool that computes them rather than
estimating.

## 5 — Oracle gate

Run in this order. The order is a convention of this stack, not a measured ranking.

1. **Integration and end-to-end tests.**
2. **The declared oracle** from step 3.
3. **Mutation on the changed lines.** This gates the *quality of your tests*, not the change.

Mutation earns its place because agent-written tests can miss 15–36% of the mutations that compile, in crates a
static lint calls clean [S3]. Coverage cannot catch this: it records what *ran*, not what was *verified*.

| Check | Gate? |
|---|---|
| declared oracle passes | **yes** |
| mutants on changed lines killed or waived | **yes at tiers 2 and 3**; optional at tier 1 |
| issue-derived tests fail-before/pass-after | **yes** |
| diff scope (touched only declared files) | **yes** |
| coverage percentage | **no** — report it, never gate on it |
| LLM reviewer approval | **no** — advisory, see step 6 |

Gate on the mutation report, not a score or exit 0. A model check is extra; it never replaces mutation.

**A threshold is a trade.** On one company's incident history, gates stopped 81–91% of incident changes while
approving only 48–71% of clean ones [S1]. A gate tuned to catch everything blocks clean work and gets removed. **Tune
per context:** one simulated test-skipping policy let 0.2% of defects escape in one product and 13.4% in another
[S2]. Tier-3 gates are stricter because a false approval costs more.

**Do not report process compliance as evidence.** Review coverage and participation did not relate to
defect-proneness at one large company [S10]. Report the gate result, not that the gate ran.

**The honest ceiling.** A green mutation gate evidences *assertion strength*, not correctness: 27% of real faults
were not coupled to any common mutant [S4]. Say that when you report it.

**Do not use sampling here.** Auditing a fraction *k* of changes lets each bad change through with probability
(1−k): a 25% audit passes three quarters of bad changes. Sampling belongs in step 8.

## 6 — Bounded review

A human reads the diff, the oracle result, the waived mutants and the files not mutated. At tiers 2 and 3 a separate agent also reviews
the change (`review-code`) and its findings go to that human; they are advice. At tier 3 the human's merge to the
default branch is the approval.

- **Keep the batch small enough to review.** That is the only lever that works.
- Give the reviewer the **requirement and the check results**, not the author's rationale.
- **Do not gate on the reviewer.** Two deployments accepted 8.1% and 7.2% of generated comments [S11]; another tool's
  were accepted 36.4% of the time, and 43.3% of its rejected ones were false positives [S12]. Advisory, always.
- Review catches **intent fit** — whether the change is the thing you wanted. It is not the
  mechanism for finding slop.

## 7 — Merge, then hold the done claim

No agent merges into the default branch. A runner may merge a slice into a local integration branch once its gates
pass. A slice gets 3 attempts; then the run stops and says why. `done` is written only when the merge to the default
branch is observed — not when a reviewer accepts.
A board that says Done for unmerged work is worse than no board.

## 8 — Sample the stream monthly (retrospective only)

Once a month, audit a sample of merged changes for residual slop, with a **computed** sample
size rather than a guessed one. To detect a rate *b/n* at confidence *c*:

```
sample ≈ ceil( (n − (b−1)/2) · (1 − (1−c)^(1/b)) )
```

The rule-of-three shortcut: to detect a 1% rate at 95% confidence, sample 300 — or equivalently,
plan to expect three bad objects.

This gives a **lot-level** outgoing-quality estimate. It never certifies an individual change.

Log each finding as a `backlog` node naming its change.

Real users, shipped defect or hand rollback: [`references/incidents.md`](references/incidents.md).

## What slop is

**Definition used here:** unnecessary code volume, control-flow complexity, or maintainability debt introduced beyond
what the task requires. The word has no agreed definition [S20], so say what you measured.

| Belief | Reality |
|---|---|
| Agents produce duplicated lines | Human code had more: 27.57% against 14.29% [S15] |
| Agents reimplement instead of reusing | About 1.87× the semantic redundancy, in one repository [S16] |
| More iterations improve agent output | The best agent passed 14.8% of checkpoints, and structure eroded in 77% of runs [S17] |
| Merged means fine | 22.7% of introduced issues survived [S18]; agent lines got 49% more corrective maintenance [S19] |

Gate on **mutation and semantic redundancy**, not on duplicated lines.

## Verify before claiming done

- [ ] declared oracle passes
- [ ] issue-derived test failed before the change and passes after
- [ ] no surviving mutant is left unwaived, and unmutated files are listed
- [ ] diff touches only declared files
- [ ] change is under the batch bound, or was split
- [ ] a human read the diff with the evidence, not the rationale
- [ ] merged, and the tracker says done **because** of the merge

## Push judgement into determinism

Everything above is a tool. Prose is what remains, and it should shrink over time: strong types that make illegal
states unrepresentable; custom lint and import-boundary rules; integration, property-based, differential and contract
tests; mutation as the check on the checks; narrow formal methods for concurrent state; runtime assertions and
canaries; and a fast, hermetic CI loop. What each has been measured to do is in
[`references/rationale.md`](references/rationale.md).

Before changing this skill, run the eval described in [`references/rationale.md`](references/rationale.md).

## Anti-patterns

| Anti-pattern | Why it fails |
|---|---|
| Reviewing harder to keep up with agents | Human hours are the constraint; batch size is the lever |
| Gating on coverage | Records what ran, not what was verified |
| Accepting "it doesn't crash" as an oracle | It reveals nothing |
| Letting the agent author both the change and its check | Pseudo-oracle: wrong in the same direction as the code |
| Sampling as the per-change gate | Leaves (1−k) of bad changes passing |
| LLM reviewer as a merge blocker | Most of its comments are not acted on; it will be turned off |
| Dropping requirement ids at a lower tier | `chain.py trace` and `spec.lock` key on ids |
| One global gate threshold | Escape rates differ widely between products |
| Commissioning a study to pick this change's oracle | A code-reading question; the study outlives the slice |

## Run rules: how this stage runs

The run rules — trigger, states, labels, the command table, the comment convention and
who may write — are identical at every stage and are defined once, in [factory-router](../factory-router/SKILL.md#run-rules). Read them there; do not restate them.

Stage-specific, and only what differs at this stage: `done` is projected only when a merge is
observed. A merge you perform is the observation; an approval without a merge claims shipped work
that is not shipped.

Who runs the code change: deliver-subagent or deliver-roles carries a code change through agents and the gates.
Use it for the run; this stage's record is still required.

## Store

Reads the framed issue and its FR id. Writes its oracle result and review outcome as comments on the issue, and marks the item done only after a merge is observed. The shared rule is [../store-contract/references/store-rules.md](../store-contract/references/store-rules.md).

Boundary check, run before the item is marked done: `bun <skills>/store-contract/scripts/check-boundary.ts --skill ck-ship --item <nodeId>`.

Vocabulary: a state is one of `backlog`, `todo`, `in-progress`, `done`, `canceled`, and a label is one listed in [store-contract section 6](../store-contract/references/store-contract.md#6-statuses-and-the-label-vocabulary). Check a state before reporting it: `bun <skills>/store-contract/scripts/check-boundary.ts ... --state <state>` refuses one outside the vocabulary.
