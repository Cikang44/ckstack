# Brief: find better methodologies for ckstack's three research skills

## Your mission

`ckstack` holds three research skills that form a pipeline: **evidence-study** produces evidence,
**study-synthesis** merges finished studies, **study-review** judges one. All three were written
from a bounded evidence pass that read a handful of comparator repos and four methodology sources.

That pass was narrow. Your job is to widen it: find **methodologies** — not features, not tools —
that would make these three skills produce more reliable research. You are expected to come back
with methods the existing skills do not contain, and with an honest verdict on the ones they do.

**You are a research agent, not an editor.** Do not edit the skills. Produce recommendations with
evidence. Someone else will implement.

## Read these first, in this order

1. `~/.claude/skills/evidence-study/SKILL.md` — 500 body lines, the protocol proper
2. `~/.claude/skills/study-synthesis/SKILL.md` — 256 body lines, the merge stage
3. `~/.claude/skills/study-review/SKILL.md` — 191 body lines, the appraisal stage
4. `~/.claude/skills/evidence-study/references/protocol-notes.md` — the v2 rationale and its sources
5. `~/.claude/skills/evidence-study/scripts/validate-run.js` and `validate-quotes.js` — the only two
   executable checks in the stack. Read them; they show what is mechanically enforced versus merely
   described.

Read them as an outsider would. You are looking for what is **missing or wrong**, not for what to
praise.

## What the three skills currently claim

**evidence-study** (500 lines, at the ceiling): effort/breadth/budget parameter; phases 0-5;
a fact ledger where each fact carries `Provenance` (primary/secondary/inference/unknown) ×
`Support` (corroborated/direct/partial/contradicted/absent/unjudgeable); a verbatim quote span per
fact; supersession-never-edit for corrections; two instrument re-verification rules; a closing
phase that hands off to the other two skills.

**study-synthesis** (256 lines): a four-way merge index (keep/merge/conflict/drop); a five-field
conflict record (`ISSUE/TYPE/CLAIM A/CLAIM B/RESOLUTION/CAVEAT`); an inflation pass; "count runs,
not facts" for weighting; report the spread not just the centre; provenance is inherited and never
upgraded.

**study-review** (191 lines): three verdicts (accept/extend/antithesis); review the method not the
conclusion; grade the claims by decision weight; reproduce the method's own falsification test; a
decision tree for choosing the verdict; spawn a child `evidence-study` run for an antithesis.

## Hard constraints — recommendations must fit these or say why they cannot

- **Markdown-only.** No runtime beyond `node` and the Python standard library. No packages, no
  Docker, no Postgres, no external service the operator must run.
- **The store is an issue tracker** (itsaplan). Facts are comments on a ledger issue. Anything that
  needs a database or a file tree is a pattern to adapt, not a thing to install.
- **`SKILL.md` body must stay under 500 lines** for the host's progressive-disclosure guidance.
  `evidence-study` is at exactly 500 — any addition must name what it displaces.
- **One operator, 13 skills.** Machinery that pays off at 60+ skills (packs, routers, lock files,
  orchestration layers) is out of scope. Say so if a method only works at scale.
- **Checks should be scripts where the check is arithmetic.** Prose a model may skip is the current
  weakness.

## Already established — do NOT re-derive, cite instead

These were measured; treat them as given and build past them:

**E1.** Citation-claim mismatch: 19.8% fabricated + 18.3% major errors in GPT-5-generated reviews, with
  every citation resolving to a real paper (Springer s41347-026-00630-6). Earlier models: 55%/18%
  GPT-3.5/GPT-4, 19.9% GPT-4o, 28.6-91.4% across three models.
**E2.** Claim inflation: 41.3% of citing papers state a stronger claim than the source they cite
  (Drug Safety 2025); 19.3-24% of citation inaccuracies are chain-propagated (Clin Sci 2021).
**E3.** Single vs dual screening: 13.4% of relevant studies missed by one reviewer vs 2.5% by two
  (Gartlehner, J Clin Epidemiol 2020).
**E4.** Reviewer checklists have **no measured effect**: +2.7 points, P=.31, n=421 (JAMA Netw Open 2023).
  A second expert did work: +5.5, 95% CI 4.3-6.7. Mandated forms decay: 100% documented vs 3.5%
  observed compliance.
**E5.** Cochrane prohibits vote counting outright; GRADE makes inconsistency inapplicable to a single
  study and warns subgroup explanations "ultimately prove spurious".
**E6.** LLM risk-of-bias agreement is kappa 0.06-0.13; no validated LLM GRADE rating exists.

**The trap to avoid:** the previous pass stopped at "verify citations". That was one finding dressed
as a conclusion. Do not converge early.

## Your explorative mandate — go where the previous pass did not

The prior pass read: comparator skill repos, four citation-fabrication papers, Cochrane ch.10/12,
GRADE. **Everything else is open.** Strongly consider these literatures, which were not touched:

- **Intelligence analysis.** ICD 203 analytic standards, structured analytic techniques, the
  "confidence vs likelihood" separation. This field has spent 60 years on exactly the problem these
  skills have: expressing uncertainty so a decision-maker is not misled.
- **Forecasting.** Tetlock's superforecasters: what made them better (base rates, granular updates,
  aggregation of many independent judgements). Does any of it transfer to a research skill?
- **Audit and accounting.** Materiality, sampling, the audit trail, professional scepticism,
  "sufficient appropriate evidence", and why auditors must document what they did not test.
- **Software engineering.** Postmortems, blameless review, code review's measured catch rate,
  the null result on review checklists, and how incident review separates detection from response.
- **Law and evidence scholarship.** Weight of evidence, burdens of proof, admissibility, the
  distinction between relevance and reliability, and how courts handle conflicting expert testimony.
- **Journalism and fact-checking.** SIFT, claim decomposition, how professional fact-checkers differ
  from experts (they read *less*, laterally).
- **Decision science.** Pre-mortems, reference classes, base-rate neglect, the planning fallacy,
  and what actually reduces overconfidence.
- **Library science.** Systematic review methodology beyond Cochrane: rapid review, meta-synthesis,
  qualitative synthesis (the meta-ethnography tradition), PRISMA 2020, and living reviews.
- **The hard question the skills avoid:** what makes a *synthesis* trustworthy when its inputs are
  not independent? Look for methods that handle correlated evidence.

For each source: prefer primary (standards, handbooks, peer-reviewed papers). Treat marketing and
listicles as leads only. Never invent a number, URL or quote.

## Known traps — you will hit these

1. **Scouts may die.** Earlier subagents were killed by stream timeouts after two hours and returned
   nothing. Keep each workstream to **≤15 tool calls**, yield early with partial findings, and never
   retry a hanging call.
2. **The checklist null.** E4. Any recommendation of the form "add a checklist" must engage with the
   RCT that found no effect, or it will be rejected.
3. **The pseudo-oracle.** The skills' own `ck-ship` skill names this: an agent judging its own output
   tests a proxy, not the thing. Any method that asks the same agent to grade its own claim is
   suspect unless it explains why that is not the case.
4. **Mandated forms decay.** E4's second half (100% documented vs 3.5% observed). A rule enforced by
   asking nicely is not enforced; say what machine enforces yours.
5. **Do not propose a tool.** "Use Zotero", "adopt Elicit", "call Consensus" is not a methodology.

## Deliverable

A single report. For each recommendation:

```
## R<n> — <the methodology, named>

Found in:      the field and the specific source(s), with URL and access date
What it is:    3-5 sentences, enough that a reader who has not read the source can apply it
Why it fixes:  which failure it prevents, citing E1-E6 above, or new evidence you find
Fits how:      the exact edit to evidence-study / study-synthesis / study-review —
               section name, roughly what it says, what it displaces to stay under 500 lines
Already there? does a current skill already do this? If partly, what is missing
Cost:          what it costs to run (calls, reading, latency) and what it cannot catch
Evidence grade: primary / secondary / inference, and support: direct / partial / corroborated /
               contradicted / absent — using the skills' own two-axis vocabulary
Falsifier:     what evidence would show this recommendation is wrong
```

Then:

- **Rank** the recommendations by expected value, and **state the weights you used** and why.
- **Name the three you would do first** and the three you would refuse, with reasons.
- **List what you could not find**, with where you looked. An absence is a finding.
- **Argue against your own top recommendation** in a paragraph. A recommendation without its cost
  is advocacy.

## Acceptance

You are done when a reader can:

1. Take any recommendation and apply it without opening your sources.
2. Tell, for each one, whether the skills already have it and what specifically is missing.
3. See an honest grade on each claim, including `absent` where you found nothing.
4. Read the three refusals and understand why they were refused.

A report with twelve recommendations and no refusals has not been judgment, it has been search.