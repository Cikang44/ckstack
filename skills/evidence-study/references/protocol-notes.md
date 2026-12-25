# Protocol notes — rationale, failure modes, budgets

Loaded on demand from `SKILL.md`. Read this when you are changing the protocol, when a run
fails in a way the main file does not explain, or when you need to size a task.

## What changed in v2, and why

Nine changes, each from an adversarial evidence review (report and full source list in
`references/evidence-study-review/`). Recorded here so a future editor can supersede rather than guess.

| Change | Evidence |
|---|---|
| **Two grade axes** (Provenance × Support) replacing `V/R/I/?` | Five independent traditions split the axes: GRADE separates certainty from recommendation strength; Admiralty is a 6×6 reliability × credibility code; IPCC uses evidence × agreement; Wikidata keeps rank orthogonal to references; ICD 203 forbids combining likelihood and confidence in one sentence. Collapsing them produces documented anomalous rankings. |
| **Effort/breadth/budget** as three controls, each level stating its bias cost | Anthropic publishes an agent-count ladder (1 agent / 3–10 calls; 2–4 subagents / 10–15 calls each); OpenAI separates an effort enum from a hard tool-call ceiling; Anthropic calls effort "a behavioural signal, not a strict token budget". Rapid review in evidence synthesis is the published precedent for a second, deliberately degraded mode *with a stated bias cost* — the measured cost of a single screener being ~13% of relevant material missed against ~3% for two. |
| **Triage before grading** | Expert fact checkers beat PhD historians on source credibility by reading *less* — leaving the page in a median 37 seconds. SIFT's author states the shallow path is the normal case, not the degraded one. |
| **Assumptions re-tested in Phase 5** | The origin study's headline error: a $612/month result where $3/month was correct, because the scale assumption was written down and never revisited. |
| **Adversarial pass** | Devil's advocacy and dialectical inquiry beat consensus on decision quality. Alternative techniques were rejected on evidence: ACH fails across six experiments and may harm; no controlled trial of red teaming was found. |
| **Coverage check + sourced summary** | The origin study cited 107 of 186 facts in its report and **zero** in its executive summary, while complying with the old Phase 4 text. |
| **Search-flow record** | PRISMA mandates naming every source and the date each was last searched, plus counts at each screening stage; the counts are what make "we stopped" auditable. Adopted as two lines, not a checklist, because endorsement without enforcement measured *worse* compliance (64.9% with vs 73.0% without). |
| **Synthesis reserve + stop reason** | Unconstrained retrieval consumes the budget and starves the write-up; a shipped research product encodes a reserve and a stop-reason enum. |
| **Step ceiling ≤15, split rather than extend** | Per-step reliability ~0.61 compounds geometrically, and every model measured fell to near-zero within 16 agentic steps. Truncating context made decay *worse*, so it is not the cost control. |

Rejected, with reasons: the Admiralty digraph as a notation (practitioners collapse it to the
diagonal; the two fields carry the same information without a re-learning pass); GRADE and RoB 2
apparatus (28 minutes per outcome for one trained rater); ACH (may harm); system-versioned
storage (migration cost dwarfs the benefit at markdown scale — use generated back-references
instead).

## Failure modes this protocol is built to prevent

| Failure | What it looks like | Counter |
|---|---|---|
| **Silent disambiguation** | Picking a plausible number instead of asking | Assumptions are explicit, numbered, and re-tested in Phase 5 |
| **Invented precision** | "$612/month" with no trace to a rate | Every derived number shows arithmetic to a graded fact |
| **Context loss** | The plan dies with the window | Store-first; charter status block |
| **Subagent prose** | Fluent findings nobody can audit | One claim per fact, two-tag graded, one findings comment |
| **Inflation** | 40% more words, no new decisions | Detail is scored, page count is not |
| **Checker false positives** | A gate failing correct text | Re-verify the instrument before editing the artefact |
| **Stale self-description** | Summary contradicts the body | Regenerate counts from the artefacts, never by hand |
| **Two axes collapsed** | Every fact `primary + direct` | Fill the axes from different evidence, separately |
| **Unaudited summary** | The executive summary cites nothing | Summary carries fact IDs like the body |
| **Starved synthesis** | Retrieval eats the whole budget | Reserve, plus a recorded stop reason |

## Budget guidance

The effort parameter sets the budget. The table below is the floor for one task, not a run:

| Task shape | Calls | Depth |
|---|---|---|
| Single fact check | 3–5 | Stop at the first primary source |
| Comparison | 10–15 | One source per option, one cross-cutting |
| Contested or high-consequence | 20–35 | Depth-first; the option where being wrong is expensive |

Stop rule: when the last two searches added nothing decision-relevant, stop. Log the calls used —
it makes the budget real. A parent that does not check the count has not set a budget.

Diminishing returns are steep and measurable, so this is not arbitrary: one good source typically
reaches the bulk of available accuracy, and the last sources cost far more than they add. Do not
try to hit a target number of sources; stop when the next search would not move a decision.

## Effort levels: the bias cost you accept (moved from SKILL.md)

### State the bias cost you are accepting

A level is honest only if it says what it gives up. Quote the cost in the charter:

| level | what you are accepting |
|---|---|
| `quick` | One rater, no independent screen: roughly **13% of relevant material is missed** against ~3% with a second reader. |
| `standard` | Coverage gaps are invisible; no adversarial pass. |
| `deep` / `exhaustive` | Cost and time only. |

Do not invent other levels. If a run needs something between two rows, pick the higher one and
note why in the charter.

## Where the rules came from

Moved out of `SKILL.md`, which keeps the rules.

- **Two grade fields, not one letter.** `primary + contradicted` (the vendor's own page contradicts the claim) and
  `secondary + corroborated` (three field reports agree, stronger than `primary + partial`) cannot be said with one
  letter, and `unknown + unjudgeable` is the honest thin-evidence case, distinct from "we found nothing".
- **Corrections are supersessions.** Two defects found this way in the origin study: a fact charged a per-session fee
  that was the code-interpreter meter, not the service being priced; and a cost scenario recomputed $0.11 different.
- **Quote every passage.** The measured failure it guards: 41.3% of citing papers state a stronger claim than the
  source they cite, and 19.8% of citation-claims in generated reviews were fabrications attached to citations that
  resolved to real papers.
- **Check the checker.** In the origin study, checkers were wrong more often than the artefacts:

| Checker claimed | Reality |
|---|---|
| Boundary semantics missing from 86% of requirements | A *point* predicate has no range; the check passed vacuously and penalised correctly written text |
| Three requirements lost their obligations | Those three already carried the attribute; the comparison truncated them and manufactured a mismatch |
| Audit findings missing from a rendered page | They rendered as code spans, not bold; the verifier searched for the wrong markup |
| Subagents failed to persist findings | The write tool did not accept filesystem paths; the failures were tool probes, not agent errors |

Each false positive, if "fixed" in the document, would have introduced a real defect.

