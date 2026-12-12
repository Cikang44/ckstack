---
name: study-synthesis
description: Merge several finished evidence studies into one decision, without re-searching and without losing the provenance of any claim. Use when the ledger already holds the evidence — two or more studies answer parts of one question, a decision needs everything already known, or you suspect the same claim was graded differently in different runs.
---

# Study Synthesis

A synthesis is not a summary. It is a **new claim set built from facts that already exist**, and
it is judged by one thing: whether a reader can trace every sentence in the output back to a fact
ID in one of the input ledgers.

**Ends with:** one `[REPORT]` whose every claim cites an existing fact ID, a list of what changed
grade when the studies disagreed, and a list of the questions the existing evidence cannot answer.

## When this is the right skill

| Situation | Use |
|---|---|
| The evidence exists; the decision is new | **this skill** |
| The evidence does not exist | `evidence-study` |
| You doubt one study's method | `study-review` |
| You want to extend one study with new sources | `evidence-study`, as a child run |

**The discriminator, in one question: will you retrieve new evidence?**
- Zero new sources, and the question is what the existing facts add up to → `study-synthesis`.
- Zero new sources, and the question is whether one study's *method* holds → `study-review`.
- Any new source at all — including one contradicting page → `evidence-study`. Contradiction is
  new evidence, so it is not a synthesis, and it is a review only if the study's method is what
  you are questioning.

Do not synthesise to avoid work. A synthesis whose conclusion needs one fact nobody has is a
synthesis with a hole; name the hole rather than filling it with a plausible sentence.

## The one rule

**Provenance is inherited, never upgraded.**

A fact enters the new report carrying the grade it was given in its own ledger. You may not
strengthen `partial` to `direct` because it now appears twice. Two copies of the same claim are
**one** fact with two citations, not corroboration — unless the sources are genuinely independent,
and saying they are is a claim you have to justify in the `Detail` field.

## Phase 0 — Inventory before argument

Before writing a single sentence, enumerate what you actually have.

1. **List the input studies** from the project study index (the document that names each study's
   root, ledger and map or report), not by scanning the node list: study id, root node, ledger
   node, map or report, date, effort. A study missing from the index is a gap to record, not a
   study to add silently.
2. **Count the facts** in each ledger, and note the ID scheme (`F12` vs `F1.7` — they are not
   comparable, so keep the source prefix: `APIPE-26/F12`).
3. **Record each study's stop reason and stated limitations.** A study that stopped at
   `budget_ceiling_reached` has weaker claims than one that stopped at `complete`, and the
   synthesis must not silently equate them.
4. **Note which decisions each study was built to support.** Two studies answering different
   questions can still bear on one; say so explicitly rather than assuming it.

If two studies used **different grade vocabularies** (for example `V/R/I/?` in an older run and
`Provenance × Support` in a newer one), do not translate them silently. Record the translation you
applied and its loss: `V` maps to `primary`, but `?` splits into `absent` and `unjudgeable`, and
the older ledger cannot tell you which.

## Phase 1 — Build the merge index

Create one `[SYNTHESIS] <question>` item as the store, with `[LEDGER-MERGE]` beneath it. The merge
index is the deliverable's skeleton, and building it is where most of the insight appears.

For each candidate claim in the input ledgers, decide one of four things:

| Decision | Meaning | What goes in the merge index |
|---|---|---|
| **keep** | relevant to the new question, uncontested | `claim → source fact ID(s)` |
| **merge** | two facts say the same thing | `claim → both IDs`, note whether sources are independent |
| **conflict** | two facts disagree | both IDs, both grades, and the discriminator that would settle it |
| **drop** | not decision-relevant here | nothing — but record the count you dropped |

### The inflation pass

Run this before the merge index is final. It is the one defect a synthesis is uniquely placed to
catch, because it is the only skill that sees several sources at once.

**Inflation** is a claim that states more than its source does. It is not rare: in a study of 622
citing papers, **41.3% used stronger causal language than the abstract they cited**, against 22.0%
that weakened it. It also originates upstream and is copied forward — press releases exaggerate
before journalists do — so a synthesis reading only secondary sources inherits the inflation and
never sees the primary. Roughly a fifth of citation inaccuracies are chain-propagated copies rather
than independent errors, which is why two inputs agreeing is not two pieces of evidence.

For every claim a decision cites, ask:

1. **Does the source still say this at the same strength?** Compare the claim's modal verbs and
   quantifiers against the source's own wording, not against another summary of it.
2. **Is there a hop?** If the fact's source is itself a summary, blog or review of a primary, the
   claim has travelled. Mark it, even if you cannot retrieve the primary.
3. **Did the claim get stronger between the input and the output?** That is the same defect
   committed by this skill. Phase 4 checks for it.

Record each hit as `TYPE: inflation` in the conflict record, with `CLAIM A` being the inflated
statement and `CLAIM B` the source's own wording. If the source cannot be retrieved to compare
against, `RESOLUTION: unresolved — do not guess` and name the missing primary in `CAVEAT`.

**Cost, stated honestly.** This pass requires opening sources, which is the expense a cheap
synthesis exists to avoid. When it is unaffordable, apply it to load-bearing claims only and say in
the report which claims were checked and which were not.

Then apply the checks that catch the two ways a synthesis goes wrong:

- **One study, one vote is not evidence.** If nine facts from one run support a claim and one from
  another contradicts it, that is not 9:1. Count **runs**, not facts; a run is one act of
  judgement repeated.
- **But counting is for weighting, never for deciding.** Using run counts to settle a conflict is
  vote counting, which Cochrane prohibits outright: "Synthesis methods that involve vote counting
  based on statistical significance have serious limitations and are unacceptable." Its power
  tends to zero as the number of studies grows. Count to stop pseudo-corroboration; decide by the
  record in Phase 2.
- **Conflicts are the product.** A synthesis that resolves every disagreement is usually one that
  ignored them. A `contradicted` claim is more decision-relevant than ten corroborated ones.
- **Gaps transfer.** If a fact was `absent`, the synthesis inherits `absent`. "We never found this"
  does not become "unknown but probably fine".
- **No fact without a decision.** For every kept claim, name which decision it moves. A synthesis
  is not a bibliography.

## Phase 2 — Record each conflict in one fixed shape

A conflict gets **one record**, not a paragraph. The shape is fixed so two runs on the same
ledgers produce comparable output, and so "unresolved" is a legal value rather than an omission.

```
ISSUE:      C-<n>            stable, monotonic, never reused
TYPE:       contradiction | tension | inflation | formulation-variant | single-source
CLAIM A:    <study>/<fact> — the claim, one sentence
CLAIM B:    <study>/<fact> — the claim, or "not addressed"
RESOLUTION: <which is better supported and why> | "unresolved — do not guess"
CAVEAT:     <what would change this resolution>
```

**`RESOLUTION` must never convert speculation into assertion.** "May be a different population" is
not a resolution; it is the caveat on an unresolved record. Write it as one.

Resolution has exactly four honest outcomes:

1. **One is wrong.** Say which, and on what basis the other's source is stronger — a vendor page
   beating a listicle is a provenance argument, not a preference.
2. **Both are right, different scopes.** The output is a scoped claim, not a winner. Write it as
   two separate claims with their scopes, never one merged sentence.
3. **Unresolved with existing evidence.** `RESOLUTION: unresolved — do not guess`, name the
   discriminator in `CAVEAT`, and move it to open questions. A legitimate result.
4. **A definitional difference.** The two studies mean different things by the same word. Name
   both meanings; unifying them by fiat has invented a fact.

**A corpus of one cannot have a conflict.** With a single source, outcome 3 is not "unresolvable" —
nothing disagreed. Record it as `single-source`, which is a statement about coverage, not about
agreement. Most of what looks like a conflict in a small corpus is this case mislabelled.

**Outcome 2 is the one to distrust.** Splitting a conflict into "different scopes" is the subgroup
rescue, and the methodological literature says the explanation is usually chance: "most putative
subgroup effects ultimately prove spurious." A scope split needs evidence that the scopes differ
*for the reason you name* — otherwise it is outcome 3 wearing a resolution's clothes.

Never resolve a conflict by averaging, softening, or dropping the inconvenient side. If a
resolution cannot name the check that would disprove it in `CAVEAT`, it is not a resolution.

## Phase 3 — Write the synthesis report

Same store shape as `evidence-study`: `[SYNTHESIS]` root, `[CHARTER]`, `[LEDGER-MERGE]`,
`[REPORT]`. Facts are notes. Corrections are supersessions.

What differs is the citation form: **every claim cites the study it came from**, not just the ID,
because `F12` alone is ambiguous the moment there are two ledgers.

```
Claim (APIPE-26/F12, primary/direct; APIPE-30/F4, secondary/partial) — …
```

Structure:

1. **Executive summary** — the merged recommendation, under 300 words, every line with a source
   study + fact ID. If the studies disagree on the headline, say so here rather than burying it.
2. **What the inputs are** — the inventory table from Phase 0, with stop reasons and limitations.
3. **Merged findings** — grouped by decision, not by source study. The reader cares what is true,
   not which run said it.
4. **Conflicts and how they resolved** — the table from Phase 2, including the unresolved ones.
5. **What none of the inputs answer** — the union of every inherited gap.
6. **Recommendation and its cost** — with the trade-off stated.
7. **The spread, not just the centre** — see below.
8. **Provenance and confidence** — coverage counts: facts read, kept, dropped, in conflict.

**Coverage is the honesty metric**: report `kept / total`, and report dropped counts by reason.
A synthesis that cites 12 of 180 facts and does not say so is indistinguishable from one that read
them all.

### Report the spread, not only the centre

A merged claim is a *centre*. If the inputs disagree in magnitude or direction, the centre can be a
value no input supports, and a tight-looking claim can hide that. Reporting a summary estimate
without its spread is explicitly called inappropriate in meta-analysis guidance: a confidence
interval around the mean "does not describe the width of the distribution", and a tight interval can
sit over a large amount of heterogeneity.

So for any claim that merges two or more inputs, report alongside it:

- the **range** of the inputs (or their IQR when there are enough to make one meaningful);
- the **direction**, when inputs disagree on sign rather than size — that is a different claim, not
  a wider one.

Within a run, the vocabulary for this is not a probability. Say `inputs: 3 of 4 agree, range X-Y`
rather than producing a number the inputs do not support. With fewer than about five inputs, a
range is the honest summary and an interval is not.

## Phase 4 — Self-critique

Cheap checks, each catching a different failure:

1. **Re-trace five claims** to their source fact, by opening the actual note. If you cannot,
   the claim is your inference and must be graded as such.
2. **Look for a claim that got stronger between input and output.** Any upgraded grade needs a
   written discriminator or it reverts.
3. **Check the drop list** for anything that contradicts your recommendation. That is the one you
   most want to have dropped by accident.
4. **Confirm the executive summary cites source studies**, not just fact IDs. This is the failure
   the origin study shipped: a summary citing nothing, in a report that otherwise complied.
5. **Confirm the synthesis needs no new evidence.** If writing it forced a retrieval, this was
   an `evidence-study` run mislabelled, and the honest move is to reclassify it.

## Failure modes this exists to prevent

| Failure | What it looks like | Counter |
|---|---|---|
| **Provenance laundering** | A `partial` claim becomes `direct` by appearing in three reports | Grades are inherited; upgrades name a discriminator |
| **False corroboration** | One fact cited three times counted as three sources | Count runs, not facts |
| **Silent vocabulary merge** | `V/R/I/?` and `Provenance × Support` treated as comparable | Record the translation and its loss |
| **Consensus by averaging** | Two conflicting numbers become "approximately X" | Four honest outcomes; no averaging |
| **Bibliography in place of judgement** | 200 lines of what each study said | Group by decision; drop what moves nothing |
| **Invisible coverage gap** | Cites 12 of 180 facts without saying so | Report kept/total and drop reasons |
| **Inflation** | A claim stronger than the source it rests on | The inflation pass; `TYPE: inflation` record |
| **Vote-count settlement** | "Three studies say X, one says Y, so X wins" | Count to weight, decide by record |
| **Centre without spread** | A merged number no input supports | Report range and direction |
| **Fabricated conflict** | One input, recorded as "unresolvable" | `TYPE: single-source` |
| **Chance dressed as scope** | "Both right, different scopes" with no evidence the scopes differ | Name the check that would disprove it in `CAVEAT` |

## Store shape

```
[SYNTHESIS] <the merged question>        ← root, one per synthesis
├── [CHARTER]                            ← inputs, method, assumptions, bias cost
├── [LEDGER-MERGE]                       ← merge index + one note per conflict record
├── [D1] … [Dk]                          ← the decisions this synthesis serves
├── [MAP]  (document)                    ← its decision register; holds no facts
└── [REPORT] (document, child of [MAP])  ← the deliverable; the node is a pointer to it

The register rows are this synthesis's outcomes. A decision in another study's register changes
only by a superseding row written in that study's own map, by its owner, never by this synthesis.
```

Conflict records are **notes on `[LEDGER-MERGE]`**, one per `C-<n>`, numbered monotonically and
never reused. A record that changes is superseded by a reply, like a fact. Do not put them in the
report body: the report cites them, it does not hold them.

Cite inputs by **study id + fact id** everywhere. A synthesis whose citations cannot be resolved
back to an existing ledger note has not stored its evidence, and
`evidence-study/scripts/validate-run.js` will fail it for exactly that reason.

## Output

One report, one merge index, one list of inherited gaps. If the studies contradict each other on
the headline, that is the output — not a problem to be smoothed away.

## Store

Reads the ledgers and registers of the finished studies it merges. Writes a `[SYNTHESIS]` node, and a conflict record for each disagreement, with its resolution. The shared rule is [../store-contract/references/store-rules.md](../store-contract/references/store-rules.md).
