# WS1 — Instruments that compete with a single-letter grade

Source: `agent://GradingInstruments` (scout, 33 calls, 32 findings: 14 V, 18 R).
All URLs accessed 2026-12-08. Verbatim extracts below; see agent for full detail.

## The decisive findings for D1

### F1.1/F1.2 GRADE grades *certainty in a body of evidence for one outcome* via eight
domains; it is not a provenance tag. The skill's `V` summarises one judgement
("is this a primary source?"), GRADE's letter summarises eight.
Grade: V — Cochrane Handbook ch.14 §14.2.1; GRADE Book.
Relevance: the skill's letter is not a weak GRADE, it is a *different instrument*
that never claims GRADE semantics. Naming that explicitly removes the false
comparison and the temptation to grow toward GRADE.

### F1.3 GRADE's authors concede certainty is a **continuum cut into four categories**,
and rating disagreements cluster at cut-points without reflecting real differences.
Grade: V — Core GRADE 1, BMJ 2024 (bmj-2024-081903).
Relevance: this is published permission for the skill's coarse scale *and* a
warning that `V` vs `R` will be a rounding argument at the boundary.

### F1.4 GRADE explicitly **refuses** a numeric score or summing algorithm.
Grade: V — GRADE handbook; Murad et al., J Clin Epidemiol 2016.
Detail: "Creating a scoring system to objectify judgments was popular in the 1990s
but was shown to misguide decision makers."
Relevance: do NOT "fix" the letter by making it point-scored.

### F1.5 Separating *certainty of evidence* from *strength of recommendation* is
described by GRADE as **its defining feature**. The second axis is not another
evidence grade — it is the decision's own axis.
Grade: V — GRADE EtD framework (book.gradepro.org).
Relevance: **the strongest precedent for the author's C1/C2 fix.** The skill
should keep the letter as evidence and add a *decision-consequence* field
("if wrong, the cost model is rebuilt" vs "if wrong, nothing changes").

### F1.6 GRADE guideline 26 requires **two components per statement** — effect
magnitude and certainty — with fixed wording that encodes both in one sentence.
Grade: V — J Clin Epidemiol 2020 (GRADE guidelines 26).
Detail: a 4×4 grid, certainty × effect size, each cell with prescribed wording;
"probably" carries certainty, the verb carries magnitude.
Relevance: proves a two-field output is practical, not academic.

### F1.21 Admiralty/NATO is a **6×6 double-axis** code (A–F reliability × 1–6
credibility) with "cannot be judged" as a **non-ordinal escape value on each axis**.
Grade: V — STANAG 2511 (2003); Kelly et al., JDM 2025.
Detail: "Reliability and credibility … must be considered independently …
B2 … the same source of which the truth cannot be judged will be rated B6."
Relevance: **independently invented the skill's `?`.** The skill's `?` is validated;
what it lacks is the second axis.

### F1.22 **But** analysts do not use the axes independently: codes cluster on the
diagonal (A1, B2, C3…), and source reliability is used as a cue for credibility.
Grade: R — Kelly et al., JDM 2025.
Relevance: **kills the naive two-axis fix.** Adding a second axis without forcing
it to be derived from *different evidence* reproduces `V + high confidence`.

### F1.23 ICD 203 **forbids** combining a confidence level and a likelihood in one
sentence, by binding standard.
Grade: V — ODNI ICD 203 §(2)(b).
Relevance: the skill's `Grade` + `Confidence` pair is only hazardous if they
appear in one claim; the standard says keep them in separate expressions.

### F1.24 Kent rejected finer than ~5 probability bands **because** the underlying
judgements cannot support more precision.
Grade: V — Kent, *Words of Estimative Probability*, CIA CSI.
Detail: 11 candidate phrases rejected as "unjustifiably sharp"; final 7 bands
(93%±6 almost certain, 75%±12 probable, 50%±10 about even, …).
Relevance: the argument *for* keeping a coarse letter, and against percentages.

### F1.32 **CERQual is the best-fit template**: four named concern components per
finding (methodological limitations, coherence, adequacy, relevance), each rated
on a concern scale, one overall confidence, **explicit refusal to score numerically**.
Grade: V — cerqual.org; BMC Implementation Science 2017.
Relevance: four components is the smallest published set that separates "weak
source" from "does not apply here" — exactly what one letter cannot do.

### F1.26 Collapsing dimensions produces **anomalous rankings**: a "level 1" claim on
a thin primary page outranks a "level 2" claim on several converging field reports.
Grade: V — Glasziou et al., BMJ 2004; Das 2007 (measurable variance loss).
Relevance: names the precise inversion the skill risks today.

### F1.30 In software engineering's adoption of evidence grading, **most assessments
were applied generically to the whole review**, not per finding.
Grade: R — EMSE 2025 tertiary study of 22 papers.
Relevance: the closest-domain adoption study says the *unit* is the first thing
lost in practice → argues for a validator, not a better rubric.

### F1.31 A confidence tag with no fixed vocabulary degrades into a restatement of
confidence, losing the evidence-type information.
Grade: R — Birnbaum (LW); EA Forum explainer.
Detail: "on LW it's usually just a clunkier way of saying 'x confidence'".
Relevance: the skill's `Confidence = low|medium|high` **is this artefact**. If a
second axis is added it must be enumerated provenance, not a scalar.

### F1.12/F1.13 Hard effort numbers for a heavyweight instrument.
Grade: V — Minozzi 2020 (28 min/outcome, one rater); Crocker 2023 (47 min/result
end-to-end, 358 min/study; experienced pair 44 min/result).
Relevance: prices the decision *not* to inherit GRADE/RoB 2, and forbids any
"mini-RoB" proposal with ~6 domains.

### F1.14 The one published lever that makes a heavyweight instrument cheap per use:
a project-specific implementation document cost **~40 h once** and cut per-study
assessment from 168.5 → 41 min.
Grade: V — Minozzi 2022, J Clin Epidemiol.
Relevance: **the shape of the effort parameter's high end** — pay once in a fixed
per-grade decision table, not per run.

### F1.7/F1.8 Reliability and validity of letters are both weak.
Grade: V (F1.7: κ 0.31 → 0.66–0.72 with structure, two raters, training);
R (F1.8: GRADE levels do not reliably predict how much later evidence moves the estimate).
Relevance: an agent run has **one rater**, so it sits at the low end regardless of
rubric quality → make the *reason* auditable rather than pretending the letter is reliable.

### F1.19 The concrete instrument to steal: an **exception flag**, not a blended number.
Grade: R — vendor white paper (design principle only; thresholds unvalidated).
Detail: flags "high-truth, low-source" cases when claim veracity ≥0.80 and source
reliability ≤0.40, "rather than averaging these into a comfortable middle score".
Relevance: one-line rule that fixes the undefined `V + low confidence` state.

### F1.20 A third separable axis: **attribution correctness** — is the claim credited
to the right source? "Cross-source conflation" is a named failure mode.
Grade: R — ProvenanceGuard (arXiv 2606.18037).
Relevance: the skill's `Sources:` field asserts attribution and never checks it.

### F1.29 MCDA rejects the single composite and adds a failure mode the skill has not
considered: **rank reversal** when the option set changes.
Grade: R — Kujawski; Cinelli et al.; Roy & Słowiński.
Relevance: Phase 4's weighted matrix can reorder the top two purely from
normalisation when a third option is added.

### F1.16/F1.17 Toulmin is a **shape, not an evaluation procedure**, and was not
intended as normative; its field-dependence thesis has been argued to collapse into
relativism.
Grade: R — Cramer & Kempen; Godden.
Relevance: the value is the missing **rebuttal** field, not a new scale.

## Gaps (verbatim from the agent)

- No published effort figure exists for a **lightweight per-claim rubric**; whether
  a 3–5 min checklist retains any reliability is **not established** — needs a local
  pilot, not a citation. *This is the single most decision-relevant unknown for D2/D3.*
- **No two-axis model aimed at engineering/technology decisions.** All found are
  clinical, intelligence, or RAG fact-checking. Whether "vendor doc vs field report
  vs issue thread" maps onto Admiralty A–F is `?` — no source found.
- F1.19 is a **vendor white paper**, not peer-reviewed: take the design principle,
  not the 0.80/0.40 thresholds.
- Not chased (outside 35-call envelope): ACH inconsistency scoring, Brier-score
  calibration as an alternative to letters, W3C PROV-O.