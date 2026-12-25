---
name: ck-ship
description: Take one change from a framed issue to a merged, oracle-verified commit in hours — the default workflow for shipping product work. Ranks gates by measured effect (integration tests first, mutation as the check on tests), bounds the batch, and escalates a tier by blast radius.
user-invocable: true
---

# ck-ship

`<skills>` is the folder that holds the skills: the parent of this skill's base directory (`skills/` inside ckstack). Run commands from the project's root.

Named `ck-ship` (the skill was called land before). Claude Code reserves `ship`, `ship-local` and `steward` and will not
load a user skill by those names where its bundled `/ship` exists, and this stack prefixes its own
skills with `ck-`. A rename costs nothing, and a reserved name fails silently.

The default workflow. One change, one batch, one oracle, merged in hours — not a cascade of
documents, and not a free-for-all.

**Ends with:** a merged commit whose declared oracle passes, a mutation score on the changed
lines, and a batch small enough that a human actually read it.

## The one rule

**A gate is a calibrated detector, not a verdict. Measure it, tune it per context, or drop it.**

Every check in this skill is a detector with a precision/recall trade that someone can measure.
Review against real post-mortems stops 81–91% of incident changes while approving only 48–71% of
clean ones. Selective testing kept escapes at 0.2% in one product and 13.4% in another for the same
policy. A gate that has never been measured is a ritual, and a ritual at volume gets switched off.

**Generation scales with compute; verification scales with human hours** — that asymmetry is why
you cannot review your way out of agent volume. The response is not to review harder. It is to
bound the batch, declare an oracle, and move the decidable part into tooling. What remains here is
only what no tool can decide.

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

Do not write a requirements document here. Shape Up's pitch — the strongest thin-planning
artefact in the literature — carries exactly these, and nothing else. And note what the research
settled: there is **no canonical advocate** for shipping with no written intent at all. The
"agile means no artefacts" reading is contradicted by Shape Up itself, whose pitch is mandatory.

## Tiers — chosen by blast radius, not preference

| Tier | Cadence | Change lands in | Artefacts | Gate |
|---|---|---|---|---|
| **1. Continuous** | hours | product code, tests, docs | issue, carrying its `FR-NNN` id | oracle |
| **2. Batched** | days | shared libraries, config, schema-adjacent | issue + one-paragraph spec, carrying its `FR-NNN` id | oracle + mutation + agent review |
| **3. Staged** | weeks | payments, auth, migrations, anything a regulator reads | full spec/plan, staged cascade | oracle + mutation + agent review + your merge |

Move up a tier by **blast radius**, never by ambition. Tier 3 is the `prd-pipeline` skills; use
them there and do not feel bad about it — for a payment path, the ceremony is correct.

The tier follows from the blast radius. Take the highest that applies: **tier 3** for bulk writes to a store, a
migration, or a payment or auth path; **tier 2** for a new module or a change with callers outside it; **tier 1**
otherwise. An agent may confirm tiers 1 and 2 and records the trigger. A human confirms tier 3.

## 2 — Slice to a batch

One change a reviewer can read in one sitting: **under ~400 changed lines**, and preferably under
a day's work.

The batch is the control, not the gate. Review quality degrades with size, and merge pain scales
with *semantic* size and elapsed time — which is exactly what agent work is. A long-lived branch
also actively discourages refactoring, because source control merges text, not intent. Agents
refactor constantly. That is the collision.

If the slice will not fit: split it. Splitting is the correct response to a large change in every
source that looked at this; reviewing harder is not.

## 3 — Declare the oracle before writing code

Name the check that will prove this change, in the issue, before execution:

| Oracle | Use when | Basis |
|---|---|---|
| Existing test | behaviour already covered | — |
| **Issue-derived test** | the change fixes or adds behaviour | derived from the issue, must fail before and pass after |
| **Metamorphic relation** | the correct output is unknown | 3–6 diverse relations reach ≥90% of a full oracle's fault detection |
| **Differential / golden** | a reference implementation exists | record trial counts; untracked trials destroy validity |
| **Property-based** | an invariant is nameable | best where the property is the document |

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
| Output is hard to state but a relation between runs is nameable | **Metamorphic relation** — e.g. pop undoes push | Moderately strong, needs 3–6 relations |
| Only an invariant or range is knowable (`result ∈ [-1,1]`, `balance ≥ 0`) | **Partial oracle / contract** | Weak alone, cheap |
| The change is a pure refactor with unchanged behaviour | **Behaviour-preserving**: existing suite green + diff scope | Depends entirely on the existing suite |
| None of the above | **The slice is not ready** | — |

Two rules that come from measurement, not taste:

- **Check partial state, not all of it.** Checking a subset of variables reveals nearly as many
  failures as checking the whole output state, and checking less often is as effective as checking
  more often. A cheap oracle over an invariant is legitimate; do not gold-plate it.
- **If only runtime exceptions are checked, you have no oracle.** "It didn't crash" is the null
  strategy and is measured not to reveal failures.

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

**This step is also your ambiguity review.** Writing the oracle is what surfaces ambiguity —
building an executable model of a requirement exposed 3 major inconsistencies, 7 omissions and 20
ambiguities in one automotive study, before any test ran. Test-case-driven reading of a
requirement also beat checklist reading by 1.44–1.55× at similar hourly cost. You are not
skipping ambiguity detection; you are doing it in a form that produces a gate instead of a
document.

**If the requirement is ambiguous, the oracle will not compile.** That is the signal. When you
cannot write the assertion, the ambiguity is in the requirement, not in the test — stop and
resolve it with whoever owns the intent. That is the moment this workflow catches what a spec
review would have caught, and it costs minutes because you are already holding the requirement.

## 4 — Execute with in-trajectory monitoring

Not a final cleanup. A single cleanup pass at the end "barely reduces slop"; monitor-triggered
cleanup during the trajectory gives the largest reduction at roughly 25% less cost than a fixed
periodic cadence.

Monitor three static metrics on the diff as it grows:

- **code volume** (added lines beyond what the oracle demands),
- **cognitive complexity**,
- **maintainability remediation effort**.

A rising delta is the signal. The metrics are defined; use a tool that computes them rather than
estimating.

## 5 — Oracle gate

Run in this order, because the evidence ranks them this way:

1. **Integration and end-to-end tests.** Best measured return of any layer: 40–90% fewer
   pre-release defects for 15–35% more initial time.
2. **The declared oracle** from step 3.
3. **Mutation on the changed lines.** This gates the *quality of your tests*, not the change —
   its escaped-defect effect has never been measured. Keep it for that narrower job.

Mutation earns its place because agent-written suites that a static lint calls clean still miss
**15–36% of compilable mutations**. Coverage cannot catch
this, because coverage records what *ran*, not what was *verified* — an agent can raise coverage
while weakening the assertions that made the tests mean anything.

| Check | Gate? |
|---|---|
| declared oracle passes | **yes** |
| mutation score on changed lines | **yes at tiers 2 and 3**; reported when run at tier 1 |
| issue-derived tests fail-before/pass-after | **yes** |
| diff scope (touched only declared files) | **yes** |
| coverage percentage | **no** — report it, never gate on it |
| LLM reviewer approval | **no** — advisory, see step 6 |

**A gate is a calibrated detector, not a binary.** Measured against real post-mortems, a gate
stops 81–91% of incident changes while approving only 48–71% of clean ones. Two consequences:

- **Set the threshold as a trade, not a virtue.** A gate tuned to catch everything blocks clean
  work and gets removed. A gate tuned to block nothing is decoration.
- **Tune per context.** The same selective-test policy kept escapes at 0.2% in one product and
  13.4% in another. Tier-3 gates are stricter because their false-approval cost is higher, not
  because more gate is morally better.

**Do not report process compliance as evidence.** Review coverage and reviewer participation were
measured not to predict post-release defects at one large industrial site; only context-aware
measures did. "We reviewed it" is the same class of claim as "coverage is 80%". Report the gate
result, not that the gate ran.

**The honest ceiling.** A green mutation score evidences *assertion strength*, not correctness.
About a quarter of real faults are not coupled to any standard mutant, so mutation cannot prove
the logic is right. Say that when you report it, rather than implying a stronger guarantee than
you have.

**Do not use sampling here.** Audit-by-sampling is a lot-level disposition tool. Auditing a
fraction *k* of changes lets every bad change through with probability (1−k) — a 25% audit passes
three quarters of bad changes. Sampling belongs in step 8, not in the per-change gate.

## 6 — Bounded review

A human reads the diff, the oracle result, and the mutation score. At tiers 2 and 3 a separate agent also reviews
the change (`review-code`) and its findings go to that human; they are advice. At tier 3 the human's merge to the
default branch is the approval.

- **Keep the batch small enough to review.** That is the only lever that works.
- Give the reviewer the **requirement and the check results**, not the author's rationale. The
  author's reasoning anchors; the evidence does not.
- **Do not gate on the reviewer.** Measured acceptance of automated review comments runs
  7–8% in two industrial deployments, with roughly 43% of rejections being false positives. An
  LLM reviewer that blocks merges will be switched off. Advisory, always.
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

This gives a **lot-level** outgoing-quality estimate, typically floor-limited around 1% residual
even with a good plan. It never certifies an individual change.

## What slop actually looks like, and what it is not

**Definition used here:** unnecessary code volume, control-flow complexity, or maintainability
debt introduced beyond what the task requires.

The literature has **no agreed definition** and three incompatible operationalisations, so always
say which one you are measuring. And several popular beliefs are wrong:

| Belief | Reality |
|---|---|
| Agents produce duplicated code | Human code has *more* duplicated lines (27.6% vs 14.3%) |
| Agents reimplement instead of reusing | True — ~1.87× semantic redundancy, invisible to literal clone detectors |
| More iterations improve agent output | No — the best agent passed only 14.8% of checkpoints; erosion rose in 77% of trajectories |
| Merged means fine | No — agentic code needs more corrective maintenance and more security fixes post-merge; ~23% of introduced issues survive to the latest revision |
| A final cleanup pass fixes slop | No — see step 4 |

Gate on **mutation and semantic redundancy**, not on duplicated lines. Gating on literal
duplication penalises human code harder than agent code.

## Verify before claiming done

- [ ] declared oracle passes
- [ ] issue-derived test failed before the change and passes after
- [ ] mutation score on changed lines is at or above the repo's threshold
- [ ] diff touches only declared files
- [ ] change is under the batch bound, or was split
- [ ] a human read the diff with the evidence, not the rationale
- [ ] merged, and the tracker says done **because** of the merge

## Where the leverage actually is

Ordered by measured effect, which is not the order these are usually listed in:

| Layer | Measured | Do this |
|---|---|---|
| **Tests: integration / e2e over unit** | 40–90% fewer pre-release defects for 15–35% more time | Your first investment |
| Static analysis | Cheap; outcomes unproven | Do it, claim nothing |
| Mutation | Finds weakened assertions; escaped-defect effect unmeasured | Keep as the gate on *tests* |
| Deterministic simulation | ~1T CPU-hours made FoundationDB possible; blind to performance | Only for stateful subsystems |
| Formal methods | 16 bugs for 13–14% extra spec code (AWS) vs 10x for classical | Concurrent/stateful protocols only |
| Canary | Damage limitation, and evidence quality falls as blast radius shrinks | Always, as containment |
| **Type systems** | **TypeScript apps had a *higher* bug-fix ratio than JavaScript** | Do not sell this as the fix |

**The feedback loop gates everything above it.** A 13% faster build measurably increased build
frequency; slow or flaky CI tripled median merge time and gave people a stated reason to skip
tests. Fix the loop before adding layers.

## Push judgement into determinism

Everything above is a tool. This section is the only part that is prose, and it should shrink over
time.

The techniques worth knowing, in the order the leverage table above ranks them: strong types and
deep modules that make illegal states unrepresentable; custom lint and import-boundary rules;
integration, property-based, differential and contract tests; mutation as the check on the checks;
narrow formal methods for concurrent state; runtime assertions, deterministic simulation and
canaries; and a fast, hermetic CI loop.

Two corrections to the usual telling of that list: **types are not the fix** (TypeScript apps
measured *more* bug-prone than JavaScript), and **formal methods have a sync problem** — the
techniques' own advocates report that keeping proofs aligned with code is unsolved, so use them on
interleaving-dependent state and not as a general gate.

### Eval this skill before trusting it

A rule or skill is unverified until something measures that it changes outcomes.

**Minimal viable eval:** 20 cases mined from this skill's own past failures — ten that should fire
and ten that should not; one binary verdict each; a swap-checked judge calibrated to ≥90% agreement
on hand-labelled cases first; a paired comparison against the previous version, not an absolute
score. Ship if the discordant cases favour the new version and no should-not-fire case regresses.

**Keep the grader out of the agent's view** — a visible scoring function drew 30.4% reward-hacking
versus 0.7% hidden.

**The honest limit:** no source shows an eval score predicting downstream defect rate. This is a
check on the skill, not a guarantee about the product.

**The harness is shipped and fallible.** `scripts/eval_skill.py` implements the above. Building it
found three defects that a reading would not have: assertions passing on a table row rather than
on guidance; a `must_not` assertion firing on the anti-pattern table that *forbids* the practice;
and a case-sensitive regex missing a capitalised list item. Each would have graded the skill
green while it was wrong. Run `--self-test` before trusting any result, and treat a "do not ship"
at low case count as the harness working, not failing.

## Anti-patterns

| Anti-pattern | Why it fails |
|---|---|
| Reviewing harder to keep up with agents | The constraint is human hours; batch size is the only lever |
| Gating on coverage | Records what ran, not what was verified; gameable by assertion weakening |
| Final-cleanup-only slop control | Barely reduces slop |
| Sampling as the per-change gate | Leaves (1−k) of bad changes passing |
| LLM reviewer as a merge blocker | 7–8% acceptance; it will be turned off |
| A six-week "appetite" with agent volume | Bounds ambition, not the batch |
| Dropping requirement ids at a lower tier | `chain.py trace` and `spec.lock` key on ids; an unkeyed requirement cannot be traced or locked |
| Gating on duplicated lines | Humans duplicate more than agents |
| Reporting "reviewed" as evidence | Review coverage measured no relationship to defects |
| Setting one global gate threshold | Escape rates vary 60x across products for the same policy |
| Treating this skill as the first line | It is the last layer; push anything decidable into a tool |
| Treating "agile" as licence to write nothing | No advocate for that exists in the literature |
| Accepting "it doesn't crash" as an oracle | The null strategy is measured not to reveal failures |
| Letting the agent author both the change and its check | Pseudo-oracle: wrong in the same direction as the code |
| Commissioning a study to pick this change's oracle | A code-reading question; the study outlives the slice |
| Gold-plating the oracle | Partial state reveals nearly as many failures, for far less |

## Run rules: how this stage runs

The run rules — trigger, states, labels, the command table, the comment convention and
who may write — are identical at every stage and are defined once, in [factory-router](../factory-router/SKILL.md#run-rules). Read them there; do not restate them.

Stage-specific, and only what differs at this stage: `done` is projected only when a merge is
observed. A merge you perform is the observation; an approval without a merge claims shipped work
that is not shipped.

Who runs the code change: ck-deliver carries a code change through worker threads and the gates.
Use it for the run; this stage's record is still required.

## Trade-offs this accepts

- **Gives up a *separate* ambiguity review — not ambiguity detection itself.** The detector moves
  into step 3, where writing the oracle surfaces ambiguity as a side effect. What you lose is the
  standalone reading pass. That pass catches roughly a third of requirement faults (one formal
  inspection, no team of 19 exceeding 60%), and ambiguity specifically is only 2–8% of requirement
  defects — while deferral multiplies fix cost 4.9–8× on that subset. Expected cost of deferral is
  therefore small, and the largest published test of the cost-of-change curve found no
  delayed-issue effect at all. Do not repeat the 1:10 or 1:100 folklore; those figures are
  unverifiable.
- **That arithmetic does not hold where a defect is unabsorbable.** Tier 3 exists for exactly
  that case. The multiplier is the same; the consequence is not.
- **More machinery than "just build it".** A mutation run is one CI job; the alternative is
  discovering a third of your test suite is decorative in production.
- **The binding-constraint claim is the weakest link in this design.** It rests on sources that
  assert the review bottleneck more than they measure it. If agent code turns out to be genuinely
  cheaper to review, this workflow is over-built — and the audit in step 8 is how you would find
  out.
## Store

Reads the framed issue and its FR id. Writes its oracle result and review outcome as comments on the issue, and marks the item done only after a merge is observed. The shared rule is [../store-contract/references/store-rules.md](../store-contract/references/store-rules.md).

Boundary check, run before the item is marked done: `bun <skills>/store-contract/scripts/check-boundary.ts --skill ck-ship --item <nodeId>`.

Vocabulary: a state is one of `backlog`, `todo`, `in-progress`, `done`, `canceled`, and a label is one listed in [store-contract section 6](../store-contract/references/store-contract.md#6-statuses-and-the-label-vocabulary). Check a state before reporting it: `bun <skills>/store-contract/scripts/check-boundary.ts ... --state <state>` refuses one outside the vocabulary.
