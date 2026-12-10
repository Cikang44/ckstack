# `evidence-study` v2 — decision-ready review

**Question.** Which changes add real nuance, and how should a run's effort/breadth be parameterised?
**Evidence base.** 39 ledger facts from four workstreams, 76 graded findings
(WS1 20, WS2 23, WS3 18, WS4 15), 175 calls of research. All sources accessed 2026-12-08.
**Method.** Each load-bearing claim of the existing skill was paired with its strongest
published antithesis. Where the antithesis is `?` (no published counter-evidence) that is
recorded as a finding, not hidden.
**Status.** The ranking below is the study's output. **The final call is yours** — each row
states its cost so you can decline any of it.

---

## 1. What survives, what doesn't

**Survives unchanged — do not trade these away:**

| Claim | Support |
|---|---|
| Store is the memory | F3.4 (200k-truncation trigger), F4.12 (docs don't co-evolve: 7–13% of code changes update comments; 72–90% of doc/code gaps are the doc's fault) |
| Supersession over edit (Rule 1) | F4.4/F4.5/F4.6 — three independent traditions, one enforcing it at the storage layer |
| Re-verify the instrument (Rule 2) | Uncontested; the strongest rule in the skill |
| `?` as a first-class grade | F2.21 (independently invented by Admiralty as "F"/"6") |
| Volatile facts need a re-verify date | F4.13 (21% of HTTP-200 links no longer show the cited content) |
| State the weights on a weighted matrix | F1.29, F2.23 |
| Weights are the argument | F2.23 (Pareto ratio measured .73 and "50-20", not 80/20) |

**Falsified or weakened:**

| Claim | Verdict | Evidence |
|---|---|---|
| "Prefer the primary source" | **Weakened** — provenance is not monotonic in primaryness; the original may be worse | F2.2 |
| One letter can carry certainty | **Falsified as a certainty measure**, survives as a *provenance tag* if renamed | F1.1, F4.2, F2.8 |
| Grade + Confidence as-is | **Falsified** — two overlapping unlabelled axes; the failure is documented | F1.5, F1.21, F1.31, F4.11 |
| Deep reading beats lateral reading | **Falsified for source evaluation** | F2.4 (checkers beat PhD historians by reading *less*) |
| The stop rule is adequate | **Weakened** — it measures recency of novelty, not marginal decision value | F3.16, F2.21 |
| Budget table (20–35 calls) | **Falsified as descriptive** — the skill's own exemplar ran 186 facts | F1.3 in ledger; two WS agents ran 54 and 56 calls |
| Five phases as a fixed sequence | **Unevidenced in both directions**, and the strongest antithesis is from the same vendor | F3.9, F3.13 |

---

## 2. Ranked decisions

Ranked by **expected decision-quality gain ÷ added protocol cost**, with the weights stated
because the weights are the argument. I weight *evidence of a documented failure* at 0.45,
*cheapness to adopt* at 0.30, and *whether it fixes a stated user need* at 0.25.
A high-scoring item fixes something that is demonstrably broken, costs a few lines, and is
something you asked for.

| # | Decision | Gain | Cost | Score | Verdict |
|---|---|---|---|---|---|
| **1** | Split grade into two fields: **provenance** × **claim support** | 0.45 | 0.10 | **4.50** | Adopt |
| **2** | Add the **effort parameter** (two dials, §3) | 0.40 | 0.25 | **1.60** | Adopt (you asked) |
| **3** | Add an **adversarial pass** (one mandated disconfirmation step) | 0.35 | 0.15 | **2.33** | Adopt |
| **4** | Add **triage before grading** (SIFT's first two moves) | 0.30 | 0.15 | **2.00** | Adopt |
| **5** | Add **synthesis reserve + stop reasons** | 0.30 | 0.10 | **3.00** | Adopt |
| **6** | Make **assumptions revisitable** (a 6th self-check) | 0.30 | 0.05 | **6.00** | Adopt |
| **7** | Add a **coverage check** (every decision has ≥1 fact and ≥1 gap) | 0.25 | 0.10 | **2.50** | Adopt |
| **8** | Cap **worker step count**, split rather than extend | 0.25 | 0.10 | **2.50** | Adopt |
| **9** | Record **search flow counts** (PRISMA items 6/16a, cheaply) | 0.20 | 0.10 | **2.00** | Adopt |
| **10** | Permit **revisiting the workstream split** | 0.20 | 0.20 | **1.00** | Adopt at high effort only |
| **11** | Add a `falsifiers` field per fact | 0.20 | 0.20 | **1.00** | Optional |
| **12** | Replace `V/R/I/?` with a digraph (e.g. `B2`) | 0.15 | 0.40 | **0.38** | Decline — see §5 |
| **13** | Inherit GRADE domains / RoB 2 | 0.10 | 0.60 | **0.17** | Decline — 28 min/outcome |
| **14** | Add an ACH matrix | −0.20 | 0.30 | **−0.67** | Decline — F2.16 |
| **15** | Move the ledger to SQL:2011 system-versioning | 0.15 | 0.50 | **0.30** | Decline for now |

**#6 scores highest and is the one-liner I would do first.** The origin study's headline
failure — $612/month vs $3/month — was an assumption written down in Phase 0 and never
re-tested, and Phase 5's five checks do not include "is any assumption now known false".

---

## 3. The effort parameter

This is the part you asked for, and the evidence says **one dial is wrong**:

- F3.3: width (concurrent agents) and depth (calls each) have different published ceilings —
  3–5 concurrent, 10–15 calls each, >10 total implies waves. A single `N calls` conflates them.
- F3.4 vs F3.6: OpenAI separates *effort* (an enum) from *budget* (a hard integer). Anthropic
  argues effort is "a behavioural signal, not a strict token budget". Both are right for
  different artifacts.
- F2.12: the evidence-synthesis field solved this exactly, by adding a **named second level**
  with a stated restriction, a stated bias cost, and a stated appropriateness condition.

### Proposed shape

```yaml
effort: quick | standard | deep | exhaustive      # POSTURE: what the run is for
breadth: focused | balanced | wide                # AXIS: how many independent directions
budget: { calls: N, wall: 20m }                   # CEILING: hard stop, independent of both
```

**Three independent things, not one.** `effort` sets the protocol depth; `breadth` sets how
many workstreams get independent coverage; `budget` is the runaway guard. Your stated case —
"time constraint, so go broad" — is `effort: quick, breadth: wide`, which no single dial can
express.

### Level table

| effort | calls | workstreams | subagents | protocol | stated bias cost |
|---|---|---|---|---|---|
| `quick` | ~12 | 1–2 | 0 | triage → grade → synthesise. No ledger items for non-decision facts. | Single-rater, no independent screen: ~13% of relevant material missed (F2.13) |
| `standard` | ~20 | 3–4 | 3–5 | full 5 phases | Coverage gaps invisible; ~3% missed with a second reader |
| `deep` | ~35 | 4–6 | 5–8 | + adversarial pass + instrument re-verify | — |
| `exhaustive` | unbounded | by decision | waves | + revisit the split, `falsifiers` per fact, two independent screeners | — |

`breadth` interacts with `effort` only on cost, not on protocol:

| breadth | workstreams | depth/workstream | use when |
|---|---|---|---|
| `focused` | 2 | ×2 calls each | one option is already chosen; verify it |
| `balanced` | 4 | ×1 | the default |
| `wide` | 6–8 | ×0.5 | surveying a landscape under time pressure |

### What no level may reduce (the floor)

Fixed regardless of `effort`, because each is cheap and each guards a documented failure:

1. `?` remains a valid, recorded grade (F2.21).
2. A supersession is never an edit (F4.4–F4.6).
3. Volatile facts get a re-verify date (F4.13).
4. **A synthesis reserve** — the run stops retrieving when only the reserve is left (F3.17).
5. **A machine-readable stop reason** on every run (F3.17).
6. Assumptions are re-checked at the end (F1.1 origin defect).

Everything else is gated. That is the difference from today, where all of it is mandatory.

### Why these levels and not others

- The `quick` ceiling of ~12 calls comes from the skill's existing "single fact check, 3–5"
  plus triage, and from F3.1's "1 agent, 3–10 tool calls" being the *published* minimal shape.
- `deep` at ~35 keeps the existing contested band but adds the adversarial pass, because
  F3.14 shows the plan is rarely the failure (Planner 8% vs Executor 64%) — so extra effort
  belongs in verification and synthesis, not in richer planning.
- No level sets a per-worker step cap above **~15**, because F3.18 measured every model
  collapsing to near-zero within 16 agentic steps (0.61^n), and explicitly found that
  truncating context makes it *worse*.

---

## 4. The two-field grade (decision 1)

The single letter survives only if it is renamed and paired. Proposed minimal change:

```
Provenance: primary | secondary | inference | unknown     # was V/R/I/?
Support:    corroborated | direct | partial | contradicted | absent | unjudgeable
```

Two fields, filled **from different evidence**, because F1.22 showed analysts collapse two
axes into a diagonal (A1, B2, C3…) unless the axes are mechanically separated. Fill
`Provenance` from the source; fill `Support` only after reading what the source actually says.

This expresses what `V/R/I/?` cannot:
- `primary + contradicted` — the vendor's own page contradicts the claim
- `secondary + corroborated` — three field reports agree
- `unknown + unjudgeable` — the honest thin-evidence case (IPCC's ¶9 case A, F4.1)

Four proxies, no new vocabulary to learn, and the `?` you already have becomes two distinct
states. Ceiling: F1.7's kappa evidence means a single rater sits near κ ≈ 0.31 regardless —
so the *reason* stays mandatory and auditable (F1.7).

---

## 5. What I recommend declining, with reasons

**#12 the Admiralty digraph (e.g. `B2`).** It is the best-designed instrument found (F1.21,
deployed at scale per F4.11), but switching to letter+digit costs a re-learning pass, breaks
every existing ledger, and F1.22 says users collapse it to the diagonal anyway. The two-field
split in §4 captures the same information with no new notation.

**#13 GRADE / RoB 2 apparatus.** Priced out: 28 min/outcome for one trained rater (F1.12),
47 min/result end-to-end (F1.13). One published lever makes it affordable — a project-specific
implementation doc, ~40 h once, cutting assessment to 41 min (F1.14) — and that is the right
shape for `exhaustive` only.

**#14 ACH.** Fails across six experiments and may harm; the intervention that worked was
coherentising + equal-weight aggregation (F2.16). The linear ledger avoids a documented failure.

**#15 System-versioned storage.** Correct and unforgeable (F4.5), but the ledger is markdown
in a ticket tracker; the migration cost dwarfs the benefit at this scale.

**Devil's advocacy vs red teaming.** Adopt the former only. F2.15 supports a role inside the
team; F2.18 found no controlled trial of a separate red team. Do not let "add an adversarial
step" silently become "add a second team".

---

## 6. Confidence and limitations

**High confidence:** the two-axis split is needed (four independent traditions converge);
the effort parameter must be multi-axis (two vendors and one academic field converge);
an adversarial pass is the cheapest evidence-backed addition; the stop rule is under-specified.

**Medium:** the specific level boundaries (12/20/35). These are anchored to the existing
table and F3.1, not to measurement of this skill.

**Low / `?`:** whether the ledger itself improves decisions — **no primary evidence exists
either way** (WS2 gap 7). Every claim that a fact-ledger helps is an inference. Also `?`:
whether a fixed-phase protocol costs or saves anything versus an adaptive agent; every
quantitative comparison found was multi-hop QA or Wikipedia writing (WS3 gap 1).

**Self-critique findings (Rule 2 applied to this study):**
1. Two of four agents exceeded their 35-call budget (54, 56) — the budget table is not
   merely under-descriptive, it is *unenforced*. That is itself evidence for decision 2.
2. Three agents hit the same transport limitation and returned findings in-band instead of
   to disk. Their call budgets absorbed the failed writes. My instruction assumed a
   capability that did not exist — a checker-false-positive of the same family Rule 2 names.
3. My own C3 ("fractional coverage is the defect") was **refuted** by F4.2/F1.26: the defect
   is not partial coverage, it is *compression into one symbol*. I keep the superseded claim
   visible in `CRITIQUE-author.md` rather than editing it away.
4. "80/20" appears nowhere in the recommendation, per F2.23.

**Not verified:** Coulthart 2017 paywalled (per-technique ranking unverified); premortem
evidence rests on second-hand quotation; no study measures real-world decision quality for
any of these instruments.

---

## 7. Sources

All URLs accessed 2026-12-08; full URLs per finding in `WS1.md`–`WS4.md`.

| Workstream | Primary sources cited | Findings |
|---|---|---|
| WS1 grading | Cochrane Handbook ch.14; GRADE Book; Core GRADE (BMJ 2024); GRADE guidelines 26; RoB 2 guidance; STANAG 2511; ICD 203; Kent (CIA CSI); CERQual; Glasziou BMJ 2004; Kelly JDM 2025 | 20 |
| WS2 methodology | Caulfield SIFT; Wineburg & McGrew 2019; PRISMA 2020 (BMJ n71); Cochrane rapid reviews; Schwenk 1985/86; Heuer; Graber 2005; Gigerenzer 1999 | 23 |
| WS3 orchestration | Anthropic multi-agent research + context engineering + effective agents; OpenAI Responses API; Google Deep Research; ReWOO; LLMCompiler; STORM; arXiv 2609.01660 | 18 |
| WS4 provenance | IPCC AR5 guidance; PROV-DM; nanopublications; SQL:2011; COPE/NISO; ADR (Nygard); SEPIO; Wikidata; Zittrain *Perma* 2014; IETF draft-watts | 15 |

**Origin-study evidence:** `azoj-report.md` (107 of 186 facts cited), `azoj-executive-summary.md`
(**0** fact citations in the decision-maker's document — an artefact of the current Phase 4
instruction, which does not require them).

---

## 8. Your call

The four things I would do, in order, all cheap:

1. **§4 two-field grade** — 4 lines changed, biggest nuance gain.
2. **§3 effort parameter** — the feature you asked for; 3 config keys.
3. **One adversarial pass** — one paragraph in Phase 5.
4. **Assumption re-check** — one line in Phase 5's list.

Everything else is optional. Say which rows of the §2 table you want and I will write the
revised SKILL.md; say "all", or name the ones to drop.