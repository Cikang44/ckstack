---
name: study-review
description: Review a finished evidence study and decide whether to accept it, extend it, or argue against it. Use when a study's conclusions will be built on, when a report reads more confidently than its evidence supports, or when a decision hinges on one run whose method nobody has checked.
---

# Study Review

`<skills>` is the folder that holds the skills: the parent of this skill's base directory (`skills/` inside ckstack). Run commands from the project's root.

A finished study is an argument, not a result. This skill checks the argument: are the claims
supported at the grade recorded, is the method one that would have caught being wrong, and should
the next move be **accept**, **extend**, or **antithesis**.

**Ends with:** a verdict on the study as a whole, one line per defect class, and — if the verdict is
extend or antithesis — a scoped child run rather than a vague "needs more research".

## The three verdicts, and what each obliges

| Verdict | Means | Obliges you to |
|---|---|---|
| **accept** | claims are supported at their recorded grade; gaps are stated | say what it licenses and what it still does not |
| **extend** | the method is sound, the coverage is thin on a named dimension | name the dimension, the missing sources, and the new decision it would serve |
| **antithesis** | the method cannot establish the claim, or the claim is contradicted | state the competing hypothesis and the evidence that would distinguish them |

There is a fourth outcome worth naming separately and refusing: **"inconclusive but published"**.
It is legitimate for a study to end that way, but a reviewer must not launder it into `accept` by
praising the prose.

## When this is the right skill

- Someone is about to spend against a study's recommendation.
- A report's confidence exceeds what its facts can carry — the executive summary asserts what the
  body grades `partial`.
- One run is doing all the work for a decision.
- A study was built to support a decision that has since changed, so its coverage may be aimed at
  the wrong thing. The map's register shows this as a `superseded` row: read the register before
  you start, and check the coverage against the decision the register now names.

Not for: reading a study to summarise it (that is `study-synthesis`), or checking a diff (that is
`review-code`).

**The discriminator, in one question: will you retrieve new evidence?**
- Zero new sources, and the question is what the existing facts add up to → `study-synthesis`.
- Zero new sources, and the question is whether one study's *method* holds → `study-review`.
- Any new source at all — including one contradicting page → `evidence-study`. Contradiction is
  new evidence, so it is not a synthesis, and it is a review only if the study's method is what
  you are questioning.

## The one rule

**Review the method, not the conclusion you disagree with.**

A reviewer who finds the recommendation distasteful will find defects that are not there, and a
reviewer who likes it will miss real ones. Fix this structurally: **state your prior before reading
the evidence section**, and check at the end whether the review moved it. If it did not move, say
so — a review that confirms a prior is weak evidence, whatever its verdict.

## Phase 0 — Locate the artefact

Record, before judging anything:

1. The report (a document under the study map, or a `[REPORT]` node), the `[LEDGER]`, the
   `[CHARTER]`, and the map's decision register — all four. A review of the report alone is a
   review of its writing.
2. **The stop reason** from the charter. `budget_ceiling_reached` and `complete` license different
   confidence, and the report rarely says which it was.
3. **The effort level and accepted bias cost.** A `quick` run states that it missed ~13% of
   relevant material against ~3% for a second reader. Hold it to its own declared level rather than
   to `deep`.
4. **Fact count and citation count.** If the report cites 12 of 180 facts, that is the first
   finding, before any judgement about content.

If any of the four items is missing or empty, stop: the study did not store its evidence, and
`evidence-study/scripts/validate-run.js` should have failed it. A review cannot substitute for a ledger.

## Phase 1 — Grade the claims, don't restate them

Sample by **decision weight**: the facts a decision moves most if wrong. For each, open the fact itself: its child item, or its comment in the legacy form. Never open the report's paraphrase instead.

Checks, in the order that catches the most:

| Check | What a failure looks like |
|---|---|
| **Grade honesty** | Claim graded `direct` where the source says something narrower |
| **Provenance honesty** | A vendor page graded `primary` for a claim the vendor does not make |
| **The discriminator** | `corroborated` with no independent second source, or two citations of one origin |
| **Volatile rot** | A pricing or version claim with no re-verify date |
| **The chain of arithmetic** | A derived number with no visible steps to a graded fact |
| **Scope creep** | A fact about population X used to support a decision about Y |
| **The absent that vanished** | The ledger says `absent`; the report says "unclear" or omits it |
| **Inflation** | The report's claim is stronger than its own recorded quote | Compare the claim's modal verbs against the quoted span |
| **Centre without spread** | A merged figure with no range, over inputs that disagree | Ask for the range; absent means it was dropped |
| **Vote-count settlement** | "Three studies against one, so the three win" | Counting may weight, never decide |
| **Ghost conflict** | "The studies disagree" where one study is the whole input | A corpus of one cannot conflict |
| **Map holds a fact** | The map or register states a claim that cites no fact on the ledger | Every fact the map names resolves to a fact on `[LEDGER]` (F6): a legacy comment, or a child item cited by its key; `validate-run.js --map-doc` checks this |

**Items have no Falsifiers or Volatile line.** The writer does not write either for an item (not built). So an
item-held fact with no falsifier, or with no re-verify date, is not a finding under *Phase 2* or *Volatile rot*: say
so in `Not checked`, and judge the fact by its sources.

**The single highest-yield check: does the executive summary cite?** In the origin study, the report
cited 107 of 186 facts and **zero** in its summary, while complying with the protocol's text. An
uncited summary claim is the most likely place for an inference to have been promoted to a fact.

## Phase 2 — Reproduce the method's own failure test

A study is only as good as the check that would have caught it being wrong. Ask, for the study as
a whole:

1. **What would have falsified this?** If the report cannot name it, the conclusion is unfalsifiable
   and the grade is fiction. `Falsifiers` fields exist for this; their absence on load-bearing legacy facts (the item form writes none: see the note after the Phase 1 table)
   is a finding.
2. **Was the instrument re-checked?** Count how many times a checker disagreed with an artefact and
   was mistaken. In the origin study, checkers were wrong more often than artefacts — a study that
   "fixed" four artefacts on a bad checker shipped four defects.
3. **Were the assumptions re-tested?** The origin study's headline error — a $612/month answer to a
   $3/month question — came from an assumption written in Phase 0 and never revisited. Look for the
   Phase 5 assumption block; if it is absent, the study never ran the cheapest check it had.
4. **Is the recommendation's counterargument written?** Phase 5 requires it. A report that argues
   only one side has skipped it.
5. **Did the search stop for a recorded reason?** "We stopped" without a stop reason is
   unauditable, and the difference between "checked a fifth source and found nothing" and "did not
   check" is exactly what a reviewer needs.
6. **Run the quote check.** `evidence-study/scripts/validate-quotes.js` re-opens each cited URL and looks for the
   recorded span. A `failed` means the source no longer says it, or never did. `unverifiable` means
   the page cannot be read programmatically — report it, do not score it as a defect.

## Phase 3 — Choose the verdict

Decide between the three, and make the choice *mechanically* rather than by feel:

```
Are the load-bearing claims supported at their recorded grade?
├── No, and the sources contradict them        → antithesis
├── No, and the sources are simply thin        → extend (or downgrade the claim in place)
└── Yes
    ├── Does the evidence cover every decision the report serves?
    │   ├── No → extend, naming the decision and the missing dimension
    │   └── Yes
    │       ├── Is the recommendation's cost stated?
    │       │   ├── No → extend (cheap: one section)
    │       │   └── Yes → accept
```

An `extend` verdict is only actionable if it names: **the decision**, **the dimension not covered**,
**the source class that would cover it**, and **the effort**. "Needs more research" is not a verdict.

An `antithesis` verdict is only actionable if it names: **the competing hypothesis**, **the
evidence that would distinguish them**, and **what the study would have to have found to be right**.

## Phase 4 — The antithesis run

When the verdict is antithesis, do not argue in the review. Open a child `evidence-study` run whose
question is the competing hypothesis, and give it the original ledger as an input so it does not
re-derive what is already established.

The brief it needs, or it will invent scope:

```
Objective:      Test whether <competing hypothesis> explains <the original finding>.
Inputs:         <original study> ledger, facts <IDs that the hypothesis must survive>.
Must address:   <the discriminator named in the review>.
Out of scope:   <the parts of the original question that remain settled>.
Output:         facts graded on both axes, plus a verdict: original holds | hypothesis holds | both,
                scoped differently | unresolved.
Effort:         <level>; stop when the discriminator is decided either way.
```

**Both can be right.** The most common honest outcome of an antithesis run is that the original was
right about one scope and the hypothesis about another. Do not force a winner.

## Phase 5 — Write the review

As notes on a `[REVIEW] <study id>` node, with one note per phase, plus a verdict summary.

```
Verdict:      accept | extend | antithesis | inconclusive-but-published
Basis:        one sentence naming the check that decided it
Defects:      one line each — class, fact ID, what is wrong, what it should say
Not checked:  what you did not examine, and why (budget, access, out of scope)
Licenses:     what a reader may now rely on
Does not:     what the study still cannot tell them
Next:         the scoped child run, or nothing with a reason
```

**`Not checked` is mandatory.** A review that claims to have examined everything has either done an
unusual amount of work or is overstating; say which.

## Failure modes this exists to prevent

| Failure | What it looks like | Counter |
|---|---|---|
| **Fluent acceptance** | Well-written study, unsupported headline, approved | Executive summary citation check |
| **Prior-driven rejection** | Finding defects because you dislike the recommendation | State the prior first; report whether it moved |
| **Reviewing the prose** | Comments on structure and tone, no claim checks | Phase 1 checks are per-fact, not per-paragraph |
| **Verdict without an action** | "Needs more work" | Every verdict names a decision, a dimension, and an effort |
| **Forced resolution** | Antithesis run declares a winner the evidence cannot pick | "Both, scoped differently" is an allowed outcome |
| **Review as substitute** | The study has no ledger, so the review reconstructs it | Stop: an unledgered study is not reviewable |

## Output

One review item, one verdict, one scoped next step, and the verdict recorded on the affected
register row of the study's map. A review that ends in `accept` with an honest
`Does not` list is worth more than one that ends in a long list of small complaints.

## Store

Reads the report, the `[LEDGER]`, the `[CHARTER]` and the map's register. Writes one `[REVIEW] <study id>` node with a note per phase, and a new register row for the verdict. The shared rule is [../store-contract/references/store-rules.md](../store-contract/references/store-rules.md).

Boundary check, run before the review is final: `node <skills>/evidence-study/scripts/check-review.js --root <studyNodeId>`.
