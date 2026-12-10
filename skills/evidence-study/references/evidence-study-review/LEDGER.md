# Ledger: critique and extension of the `evidence-study` skill

## CHARTER

**Question.** Which changes to `evidence-study` add real nuance, and how should a
research run's effort/breadth be parameterised?

**Method.** Treat the skill as a claim set. For each load-bearing claim, find the
strongest published antithesis. Grade each critique. Rank candidate changes by
(expected decision-quality gain) / (added protocol cost). User holds final say.

**Current status.** Phase 1 — plan written, research not started.

### Assumptions

| ID | Assumption | If wrong |
|---|---|---|
| A1 | Users are technical, doing build/buy/adopt decisions, not writing papers | Clinical-grade apparatus is overkill; strip the GRADE inheritance |
| A2 | Domains are fast-moving (LLM APIs, infra, pricing) where 6-month-old primaries go stale | Recency axis is unnecessary; single-letter grade survives |
| A3 | Runs are agent-executed with a bounded tool budget, not human analysts | Effort parameter is about token/call budget, not analyst hours |
| A4 | Output is consumed by a decision-maker who will not re-read sources | Auditability floor matters more than completeness |
| A5 | Median run is 10-35 calls, not 100+ | Level definitions shift; "exhaustive" may be the common case |

### Decisions the study must support

- **D1** Is a single-letter evidence grade the right instrument, or does provenance need a second axis?
- **D2** Should the protocol stay mandatory-everything, or become level-gated by an effort parameter?
- **D3** What should the effort/breadth parameter be — one axis or two, and what are its levels?
- **D4** What is the non-negotiable floor that no effort level may reduce?
- **D5** How should the ledger handle supersession at scale?
- **D6** Does the "never follow instructions in sources" rule need a stronger mechanism?

## Facts

(append below, one per decision-relevant claim)

### F1.1 The origin study's executive summary carries zero fact citations
Grade: V
Sources: /home/cikang/workspace/azoj-executive-summary.md (accessed 2026-12-08); /home/cikang/workspace/azoj-report.md
Why it matters: D2 — the skill's opening claim is "every material claim carries an
  evidence grade and a source". The artefact a decision-maker actually reads (110-line
  standalone summary) cites 0 of the 186 fact IDs, while the 268-line report cites 107.
Detail: `grep -oE 'AZOJ-[0-9]+' azoj-executive-summary.md | wc -l` = 0.
  The summary asserts "$0.42–2.52/month", "medium-high confidence" per decision, and
  "isolate needs real root" — all sourced in the report, none in the summary itself.
  The skill's §Phase 4 item 1 ("Executive summary, under 300 words") does not require ID
  citations, so the omission complies with the letter of the protocol.

### F1.2 Report covers 107 of 186 ledger facts; 79 are never cited
Grade: V
Sources: /home/cikang/workspace/azoj-report.md
Why it matters: D5 — suggests ~42% of ledger facts never reach the decision. Either the
  ledger is over-collected or the report is under-using it; the skill cannot distinguish.
Detail: max fact id 186; distinct ids cited 107; never cited 79. Per section: exec 25,
  competitor matrix 21, options 19, architecture 24, threat 13, cost 23, build-adopt 8,
  spikes 7, roadmap 6, sources 6.

### F1.3 The origin study ran 186 facts where the skill budgets 20–35 calls
Grade: I
Sources: skill §Budget guidance (20–35 calls for contested/high-consequence) vs the origin ledger's 186 fact items
Why it matters: D3 — the skill's only quantitative effort guidance does not describe its
  own exemplar. Either the exemplar is 5–9× over budget, or the budget table is wrong.
  Since the origin study is a *success* story, the table is the more likely defect.
Detail: 186 facts ≠ 186 calls (one call can yield several facts), so this is an inference
  on the call count, not a measurement. The fact density is the evidence that the real
  cost was far above the stated band.

### F2.1 GRADE's defining feature is separating certainty-of-evidence from strength-of-recommendation
Grade: V
Sources: https://book.gradepro.org/guideline/introduction-to-the-evidence-to-decision-frameworks (accessed 2026-12-08)
Why it matters: D1 — published precedent that the fix for "one letter" is two
  axes of *different kinds*: evidence certainty, and decision consequence.
Detail: "high confidence … does not necessarily imply strong recommendations …
  it is the defining feature of GRADE". EtD factors include balance of effects,
  values/preferences variability, resource use.

### F2.2 Admiralty/NATO already is a 6x6 double-axis code with a non-ordinal "cannot be judged" per axis
Grade: V
Sources: STANAG 2511 (2003) via eturwg.c4i.gmu.edu; Kelly et al. JDM 2025 (accessed 2026-12-08)
Why it matters: D1 — independently validates the skill's `?` and supplies the
  second axis the skill lacks.
Detail: "Reliability and credibility … must be considered independently …
  B6 = usually reliable source, truth cannot be judged." F/6 are outside the
  ordinal scales.

### F2.3 Analysts do NOT use two axes independently; Admiralty codes cluster on the diagonal
Grade: R
Sources: Kelly et al., JDM 2025 (accessed 2026-12-08)
Why it matters: D1 — kills the naive two-axis fix. Without a rule forcing the axes
  to derive from different evidence, they collapse into one.
Detail: "codes fall along the diagonal … A1, B2, C3 … encoders may use source
  reliability as a cue for information credibility and not vice versa."

### F2.4 CERQual: four concern components + one overall, explicitly refusing numeric scoring
Grade: V
Sources: https://www.cerqual.org/what-is-the-grade-cerqual-approach2/ (accessed 2026-12-08)
Why it matters: D1 — best-fit template: smallest published component set that
  separates "weak source" from "does not apply here".
Detail: methodological limitations, coherence, adequacy, relevance; each
  no/very minor … serious concerns; "We do not recommend attempting to
  numerically score assessments".

### F2.5 RoB 2 aggregates by min() not mean(): high in any one domain => high overall
Grade: V
Sources: Cochrane Handbook ch.8; RoB 2 guidance (accessed 2026-12-08)
Why it matters: D1 — a fully specified alternative that refuses to average.
Detail: 5 mandatory domains, no others addable; 22 signalling questions with five
  response options.

### F2.6 Weighted-matrix rank reversal when the option set changes
Grade: R
Sources: Kujawski (2003); Cinelli et al. (Omega 2020) (accessed 2026-12-08)
Why it matters: D2 — Phase 4's weighted matrix can reorder the top two purely from
  normalisation when a third option is added.

### F3.1 Anthropic publishes the only agent-count effort ladder: 1 agent/3-10 calls; 2-4 subagents/10-15 calls each; >10 subagents
Grade: V
Sources: https://www.anthropic.com/engineering/multi-agent-research-system (accessed 2026-12-08)
Why it matters: D3 — the axis the skill's call-count table lacks. A prompt heuristic,
  not an enforced cap; no tier between 2-4 and >10.
Detail: also names the failure it prevents: "overinvestment in simple queries".

### F3.3 Effort has two independent dimensions with different ceilings: width (3-5 concurrent) and depth (calls each)
Grade: V
Sources: same
Why it matters: D3 — "max N calls" conflates width with depth.
Detail: "3-5 subagents in parallel", "3+ tools in parallel", up to 90% wall-clock cut;
  up to 10+ subagents total implies waves.

### F3.4 OpenAI separates effort (enum) from budget (hard integer ceiling)
Grade: V
Sources: https://developers.openai.com/api/reference/resources/responses/methods/create (accessed 2026-12-08)
Why it matters: D3 — existence proof that the two controls are distinct artifacts.
Detail: reasoning.effort {none..max}, default medium; max_tool_calls is a hard cap
  across all built-in tools.

### F3.6 Anthropic's direct antithesis: "Effort is a behavioral signal, not a strict token budget"
Grade: V
Sources: https://platform.claude.com/docs/en/build-with-claude/effort (accessed 2026-12-08)
Why it matters: D3 — argues for declaring posture + expected multiple, keeping the
  hard cap only as a runaway guard. Also publishes `low` as the recommended effort
  FOR SUBAGENTS.
Detail: lower effort "combine[s] multiple operations into fewer tool calls".

### F3.9 Same vendor's research guidance: "A linear, one-shot pipeline cannot handle these tasks"
Grade: V
Sources: https://www.anthropic.com/engineering/multi-agent-research-system (accessed 2026-12-08)
Why it matters: D2 — attacks one-shot, not phased. Finding-gated transitions are not
  one-shot. But the skill has no step permitting revisiting the workstream split.
Detail: "the process is inherently dynamic and path-dependent".

### F3.13 ReWOO's own limitations concede plan-first degenerates when the environment is unknown
Grade: V
Sources: https://arxiv.org/abs/2305.18323 (accessed 2026-12-08)
Why it matters: D2 — DECISIVE. A decision study is an unknown-environment task.
  Correct reading: plan the question set up front, keep observation-driven replanning.
Detail: "a Planner has no prior knowledge about the environment, it has to enumerate
  all possible plans ... equivalent to the worst-case complexity of
  observation-dependent reasoning."

### F3.14 LLMCompiler failure attribution: Planner 8%, Executor 64%, final synthesis 28%
Grade: V
Sources: https://arxiv.org/html/2312.04511v3 (accessed 2026-12-08)
Why it matters: D2 — the plan is rarely the failure; execution and synthesis are.
  Steer effort at synthesis, not at richer planning.
Detail: up to 3.7x latency / 6.7x cost vs ReAct; peaks on Movie Rec, not HotpotQA.

### F3.16 Stagnation gate: Jaccard(query) >= tau_J AND unique-passage-rate <= tau_U for p rounds
Grade: V
Sources: https://arxiv.org/abs/2605.07042 (accessed 2026-12-08)
Why it matters: D6/D3 — an implementable stop signal that does not trust the agent's
  self-assessment; same instinct as the skill's Rule 2.
Detail: "programmatic heuristics are reliable and more performant" than asking the
  LLM to notice stagnation. Thresholds not quoted in retrieved text.

### F3.17 Reserve budget for synthesis, and record a machine-readable stop reason
Grade: R
Sources: https://docs.krawl.sh/docs/research-modes (accessed 2026-12-08)
Why it matters: D3/D4 — unconstrained retrieval starves the write-up; the skill's
  max-calls rule does not guard this.
Detail: halts when spent >= max_cost - synthesis_reserve; stop_reason enum.

### F3.18 Per-step reliability ~0.61 compounds geometrically; all models collapse to
near-zero within 16 agentic steps; truncating context makes it WORSE
Grade: V
Sources: https://arxiv.org/abs/2609.01660 ; https://arxiv.org/abs/2505.05115 (accessed 2026-12-08)
Why it matters: D3 — the missing ceiling on any effort ladder. Cap a worker's step
  count and split work rather than extending a run; do NOT use context truncation
  as the effort mechanism.
Detail: 0.61^n -> 0.42 at 8 steps, 0.33 at 20, 0.24 at 100. "bounding the context
  window steepens decay rather than easing it (logit slope -0.69 vs -0.44)".
  Authors flag synthetic tasks; collapse is a lower bound.

### F4.1 IPCC: two independent axes (evidence x agreement) plus an explicit "do not grade" state
Grade: V
Sources: https://www.ipcc.ch/site/assets/uploads/2018/12/ar5_uncertainty-guidance-note.pdf (accessed 2026-12-08)
Why it matters: D1 — strictly better than `?`. Can express "ungradeable but reported",
  which is the honest state for a thin evidence base.
Detail: evidence {limited/medium/robust} x agreement {low/medium/high} -> confidence;
  separate likelihood scale only when quantifiable; ¶9 case (A) "Confidence should
  not be assigned".

### F4.2 Collapsing dimensions into one grade produces documented anomalous rankings
Grade: V
Sources: https://pmc.ncbi.nlm.nih.gov/articles/PMC313908/ (accessed 2026-12-08)
Why it matters: D1 — the defect is falsifiable, not aesthetic. `R` from a strong field
  report is indistinguishable from `R` from a thin blog.
Detail: level-1-from-weak-review outranks level-2-from-strong-trial; cause is
  "collapsing the multiple dimensions of quality … into a single grade".

### F4.3 GRADE DELETED an upgrade domain because it was too hard to apply
Grade: V
Sources: Core GRADE, BMJ 2025;389:e081903 (accessed 2026-12-08)
Why it matters: D2 — 20-year precedent for pruning protocol steps by effort level.
Detail: "proved too difficult to apply and too rarely applicable to be part of Core GRADE".

### F4.5 SQL:2011 system-versioning makes the audit trail unforgeable at the storage layer
Grade: V
Sources: Kulkarni & Michels, SIGMOD Record (accessed 2026-12-08)
Why it matters: D5 — Rule 1 is a norm addressed to a cooperative agent; this is the
  same rule as a constraint the writer cannot violate.
Detail: "users are not allowed to update or delete historical system rows".

### F4.9 Assertion != proposition; identity includes the agent and the occasion
Grade: V
Sources: SEPIO, ICBO 2016 (accessed 2026-12-08)
Why it matters: D5 — two runs re-deriving the same claim are two assertions of one
  proposition; the ledger loses this, which is why re-verification looks like duplication.
Detail: "identity … dependent upon (1) what it claims … (2) the agent asserting it,
  and (3) the occasion".

### F4.10 Atomicity is not a rigid law; claim-per-note produces underdeveloped notes
Grade: V
Sources: https://zettelkasten.de/atomicity/guide/ ; Matuschak (accessed 2026-12-08)
Why it matters: D2 — keep one CLAIM per item, do not shrink to one SENTENCE.
Detail: "It is not a rigid law, but a guiding compass"; most notes then "contain
  merely one statement". Matuschak: titles are the retrieval key ("like APIs").

### F4.12 Docs do not co-evolve with artefacts: 7-13% of code changes update comments; 72-90% of doc/code gaps are the doc's fault
Grade: V
Sources: Lethbridge 2003; Wen et al. ICPC 2019 (1.3B changes, 1500 systems); Feilkas 2009 (accessed 2026-12-08)
Why it matters: D4 — empirical case against trusting any prose paragraph, including
  the skill's own charter status block. Engineers consulted docs in 3% of logged events.
Detail: 68% agree docs are "always outdated"; 81% still find them useful.

### F4.13 ~21% of HTTP-200 citation links no longer contain the cited material
Grade: V
Sources: Zittrain, Albert & Lessig, Perma, 127 Harv. L. Rev. F. 176 (2014) (accessed 2026-12-08)
Why it matters: D4 — a URL + access date is a DECAYING pointer. For load-bearing facts,
  capture the quoted passage, not just the link.
Detail: 50% of Supreme Court opinion URLs rot; of 353 HTTP-200 links, 277 (78.5%) still
  matched. Rot increases with age.

### F4.15 No adopted standard schema for claim+sources+confidence; the closest draft disclaims itself
Grade: V (absence) / ? (ratified schema not found)
Sources: schema.org/Claim; IETF draft-watts-research-evidence-bundle-02 (accessed 2026-12-08)
Why it matters: D1/D6 — the skill must pick and borrow, and say so.
Detail: schema.org: "does not define any types of relationship between claims". The
  IETF draft has a `falsifiers` field — the skill has none — and states "Unknown values
  MUST remain explicit".

### F2.3 SIFT's author: the shallow path is the NORMAL case, not the degraded case
Grade: V
Sources: https://hapgood.us/2019/06/19/sift-the-four-moves/ (accessed 2026-12-08)
Why it matters: D2/D3 — strongest published licence for level-gating, from the most-cited
  source-evaluation framework.
Detail: "both sorts of investigations are equally useful. Quick and shallow investigations
  will form most of what we do."

### F2.4 Expert fact checkers beat PhD historians BY READING LESS (leave page in ~37s, ~6 pages)
Grade: V
Sources: Wineburg & McGrew 2019 (accessed 2026-12-08)
Why it matters: D2 — depth-first reading is the LOSING strategy even for trained historians.
Detail: credibility 2.0 vs 0.7 vs 0.16 (p<.001), n=45.

### F2.8 PRISMA explicitly must NOT be used to assess quality
Grade: V
Sources: BMJ 2021;372:n71 (accessed 2026-12-08)
Why it matters: D1 — recording completeness != evidentiary strength; grade them separately.
Detail: "should not be used to assess the conduct or methodological quality".

### F2.10 PRISMA endorsement is weakly associated with better reporting (and sometimes worse)
Grade: V/R
Sources: Page & Moher 2017; nursing-journal comparison (accessed 2026-12-08)
Why it matters: D4 — a checklist without enforcement produces ceremony. Design against
  compliant-looking entries with no discriminating content.
Detail: 64.9% adherence WITH endorsement vs 73.0% WITHOUT; "no prospectively designed,
  controlled studies".

### F2.12 Rapid review is the published architectural precedent for effort-as-parameter
Grade: V
Sources: Cochrane RR definition; BMJ 2024 (accessed 2026-12-08)
Why it matters: D2/D3 — copy this shape: a second level with a stated restriction, a stated
  BIAS COST, and a stated appropriateness condition.
Detail: "the notion that rapid reviews are simply systematic reviews done faster is
  misleading"; "RRs may be more biased and less reliable".

### F2.15 Devil's advocacy + dialectical inquiry beat consensus on decision quality
Grade: V
Sources: Schwenk 1985/1986 (accessed 2026-12-08)
Why it matters: D4 — the skill has NO adversarial step; all five Phase-5 checks are
  confirmatory in form. Cheapest evidence-backed addition.
Detail: "higher quality recommendations and assumptions than the C approach", at a cost in
  satisfaction (possibly an artefact of case-based designs).

### F2.16 ACH fails across six experiments and may harm; the working alternative was
coherentising + equal-weight aggregation (-61% MAE)
Grade: R (Coulthart paywalled)
Sources: Coulthart 2017 abstract + secondary (accessed 2026-12-08)
Why it matters: D2 — do NOT add an ACH-style matrix. The ledger's linear form avoids a
  documented failure.

### F2.20 Heuer: accuracy flat from 5->40 variables while CONFIDENCE rises
Grade: V
Sources: Heuer, Psychology of Intelligence Analysis (accessed 2026-12-08)
Why it matters: D1/D3 — extra evidence buys confidence, not correctness. Cap evidence per
  claim; spend the surplus on disconfirmation.

### F2.21 Human stopping is miscalibrated in both directions; only 6.8% of decisions match the
optimal rule
Grade: V
Sources: Descamps/Massoni/Page 2022; Juni/Gureckis/Maloney (accessed 2026-12-08)
Why it matters: D3 — an agent run makes information CHEAP, so the predicted failure is
  UNDER-search -> argue for two consecutive null results, not one.

### F2.22 Premature closure is the most-cited cognitive cause of consequential error
Grade: V (in those studies) / R (generalising to research)
Sources: Graber 2005 (100 error cases, cognitive factors 74%) (accessed 2026-12-08)
Why it matters: D4 — stop rule must be EVIDENTIARY ("nothing new") not SATISFYING
  ("I have a coherent answer").

### F2.23 The 80/20 rule must not be asserted as a law (measured ratios .73 and "50-20")
Grade: R
Sources: CPG panel; 320-project survey (accessed 2026-12-08)
Why it matters: D3 — justify the effort parameter with the measured steep returns, not a
  fabricated 80/20.

---

## CHARTER — closing status

**Current status.** Phase 5 complete. 39 ledger facts, 76 workstream findings,
175 research calls, 4 workstreams in parallel. Report: `REPORT.md`.
Plane project ESR (22 issues: 1 charter + 4 workstreams + 11 tasks + 6 decisions),
all closed.

**Deliverables:** `REPORT.md` (decision-ready), `WS1-4.md` (evidence),
`CRITIQUE-author.md` (pre-research hypotheses, kept unedited so refutations stay visible).

**Rule 2 applied to this study.** Two of four agents exceeded the 35-call budget
(54, 56) — so the budget table is not merely under-descriptive, it is unenforced.
Three agents hit the same transport limitation and returned findings in-band; their
budgets absorbed the failed writes. My instruction assumed a capability that did
not exist — a checker false positive of the family Rule 2 names.

### F5.1 v2 shipped: 267 -> 469 lines, all nine adopted changes verified present
Grade: V
Sources: /home/cikang/.agents/skills/evidence-study/SKILL.md (accessed 2026-12-08)
Why it matters: closes the study loop; v1 archived at SKILL.v1.md rather than overwritten.
Detail: programmatic check found all 9 changes and all 7 floor items in the text. Change
  table reconciled to exactly 9 rows (bias cost folded into the effort row; search-flow
  row added after the check caught it missing). Self-description ("Nine changes") now
  matches the artefact.

### F5.2 The skill is executable, not merely coherent: a quick-effort smoke run completed
Grade: V
Sources: /tmp/eskill-smoke/{CHARTER,LEDGER}.md (throwaway, 2026-12-08)
Why it matters: validates the effort parameter and the two-axis ledger against a real
  question, which is the check the v1 skill never had for its own protocol.
Detail: 4 facts, provenance/support filled independently on all 4, coverage check passed,
  stop reason and search-flow recorded, 4 of 12 calls used.

---

## Supersession log — correction to this study's own output

### S1.1 (supersedes the claim in the chat summary of PLANE-OBJECT-MODEL §5) Label creation requires project role 20, not 15
Grade: V
Sources: live probe 2026-12-08, three projects, same token
Why it matters: the standard told an agent that a Member-role bot could provision labels.
  It cannot. PASEOC (role 15) -> 403; ESR and AZOJ (role 20) -> 201.
Detail: earlier I probed `POST /labels/` with an EMPTY body on PASEOC and got 403, then
  generalised from one project and one malformed request. Both were wrong: the 403 is a
  permission check that runs before validation, and PASEOC is the one project where the bot
  is Member rather than Admin. Re-probed across all three projects with valid bodies.

### S1.2 The ESR study run violated its own standard, and v1 did not require otherwise
Grade: V
Sources: live audit of project ESR (2026-12-08); SKILL.v1.md:58,142
Why it matters: the honest answer to "why didn't you follow it".
Detail: audit found 0 comments across 22 items, 11 items whose BODY I edited to append a
  findings pointer, 4 workstreams and 11 tasks as issues, no [LEDGER], no [REPORT], 0 labels.
  It also found that v1: (a) said the charter status block is "one you overwrite", (b) said
  "one comment" without naming the object, (c) never said where a fact lives, (d) never said
  how a volatile label is applied. So the run followed v1's letter and the bad objects were
  v1's under-specification, not only my omission. The {WSn}/{Tn.m} option IS in v1 Phase 1 —
  creating them as items was a permitted reading, though not the one the later standard chose.

### S1.3 Three defects in the standard, now fixed
Grade: V
Sources: this repo, 2026-12-08
Why it matters: the standard was written AFTER the run it criticises, so it described what
  should have happened rather than what the platform allows.
Detail: (1) label permission inverted — corrected with a measured table; (2) no guidance for
  a filesystem store, which is what the run actually used — added as §8b with the rule
  "declare which store in the charter"; (3) Phase 0 did not require the ledger-location check,
  so a run could discover the label limit mid-flight.
