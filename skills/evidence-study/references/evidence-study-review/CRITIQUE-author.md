# Author's critique of `evidence-study` (written before agent findings)

Independent read of SKILL.md, 268 lines. These are my claims, graded as `I`
(inference) unless a source is named. They are hypotheses for the agents to
confirm or kill, not conclusions.

## Structural defects

### C1 — Grade and Confidence are two overlapping axes with no stated relationship
The ledger carries **both** `Grade = V|R|I|?` **and** `Confidence = low|medium|high`.
Nothing says how they combine. `V + low confidence` is undefined: does a verified
primary source with low confidence mean the source is weak, or that the claim is
narrowly scoped? Two fields that can disagree without a rule is how a reader ends
up trusting the wrong one.

**Hypothesis:** they are trying to express *source quality* and *claim support*,
which are genuinely two axes — but the protocol names neither. Collapsing them
into one letter (V) while keeping a second unlabelled axis (Confidence) is the
worst of both.

### C2 — Assumptions are declared and never revisited
Phase 0 mandates an assumptions block with impact-if-wrong. Phase 5's five
self-critique checks do **not** include "is any assumption now known false?".
The origin study's own headline failure — $612/month vs $3/month — is exactly an
assumption that was written down and never re-tested once evidence arrived.

**Hypothesis:** this is the single highest-value missing check, and it is cheap.

### C3 — No falsification structure
Every fact records support. Nothing records what would *refute* it, or what
evidence would flip the decision it affects. The protocol is confirmation-shaped:
seek, grade, record. Toulmin (rebuttal/qualifier) and ACH (competing hypotheses)
both exist to make refutation explicit; the skill borrows neither.

### C4 — Phase 1 apparatus is mandatory at every size
Charter + `[WSn]` + `[Tn.m]` + `[LEDGER]` + `[D1..Dk]` is ~10 items before the
first search. For the "single fact check, 3–5 calls" case the skill explicitly
says *don't use it* — so the floor is 10 calls, which means the "Comparison,
10–15 calls" band is mostly bookkeeping. No level-gating exists.

### C5 — "Re-verify the five weakest facts" has no measure of weak
Self-critique item 1 is unfalsifiable as written. Weakest by grade? By volatility?
By how much a decision depends on it? A subagent will pick arbitrarily.

### C6 — No coverage check between decisions and facts
`Affects: D1, D4` is free text. Nothing verifies every decision has ≥1 fact and
≥1 recorded gap. A decision with zero supporting facts can ship in the report
with no warning.

### C7 — Findings format has no slot for counter-evidence or contradiction
The subagent format is `<claim> -> <fact ID> (<grade>)`. No field for "contradicts
F3" or "searched for disconfirmation, found none". A finding that survives an
attempted refutation is stronger than one that was never challenged, and the
format cannot express the difference.

### C8 — The stop rule is about the last two searches, not about decisions
"Stop when the last two searches added nothing decision-relevant" measures recency
of novelty, not marginal value to a decision. A run can stop while D3 has no
evidence at all, because the last two searches *did* add something — to D1.

## Missing parameter (the user's explicit ask)

### C9 — No effort/breadth parameter
`Budget guidance` is a table mapping *pre-existing* task shape to call counts.
That is a post-hoc label, not a control. Nothing lets a caller say "I have 20
minutes, cover breadth" vs "I have an hour, go deep on option 3".

**Candidate shape (to be ranked against agent findings):**

```
effort = quick | standard | deep | exhaustive      # one dial
  quick      ~10 calls, 1-2 workstreams, no subagents, ledger inline
  standard   ~20 calls, 3-4 workstreams, ledger required
  deep       ~35 calls, full phase 1-5
  exhaustive unbounded, adds disconfirmation pass + instrument re-verification
```

with two derived knobs the effort level sets:
- **breadth**: how many independent options/workstreams get coverage
- **depth**: calls per workstream, sources per claim, verification rounds

Open question for the study: is one dial enough, or does "broad but shallow"
vs "narrow but deep" need to be selectable independently? My prior: one dial is
enough for a default, plus an explicit `breadth_bias` override for the case the
user named (time constraint → breadth over depth, or focus).

## Things I think are genuinely good and should not be traded away

- **Store-first memory** (the one rule). This is the load-bearing idea.
- **`?` as a first-class grade.** Rare and correct.
- **Supersession over edit** (Rule 1). The $0.11 example proves it.
- **Re-verify the instrument** (Rule 2). Highest-yield rule, per the skill's own data.
- **Volatile facts need a re-verify date.** Correct and cheap.
- **Weights must be stated for a weighted matrix.** The best sentence in the skill.

## What I am NOT proposing

- Replacing markdown/Plane with a database. Cost exceeds benefit at this scale.
- Formal GRADE domains. Inherited overhead for a decision memo.
- Removing any existing rule to make room. Additions must be gated by effort level,
  not paid for by deletion.