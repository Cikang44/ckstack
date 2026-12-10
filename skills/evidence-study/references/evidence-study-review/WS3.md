# WS3 — Agent research orchestration and effort scaling

Source: `agent://AgentOrchestration` (scout, 32 calls). All URLs accessed 2026-12-08.
Task IDs: T3.1 (effort heuristics), T3.2 (plan-vs-interleaved), T3.3 (adaptive depth/stopping).

## Effort scaling — the published ladders

### F3.1 Anthropic publishes the only **agent-count** effort ladder.
Grade: V — anthropic.com/engineering/multi-agent-research-system
Detail: "Simple fact-finding requires just 1 agent with 3-10 tool calls, direct
comparisons might need 2-4 subagents with 10-15 calls each, and complex research
might use more than 10 subagents with clearly divided responsibilities."
It is a **prompt heuristic, not an enforced cap**. No tier between "2-4" and
">10"; no per-subagent cap at the complex tier.
Relevance (D3): the axis the skill's call-count table lacks. Names the failure it
prevents: "overinvestment in simple queries, which was a common failure mode".

### F3.2 Effort, not architecture, is the dominant explanatory variable for quality.
Grade: V — same source.
Detail: token usage alone explains **80%** of BrowseComp variance; tokens + tool
calls + model choice explain **95%**. Agents use ~4x chat tokens; multi-agent
~15x. Multi-agent beat single-agent Opus 4 by **90.2%** on an internal eval.
Caveat: single vendor, internal eval, no published n or rubric.

### F3.3 Width and depth are separate dimensions with different ceilings.
Grade: V — same source.
Detail: "the lead agent spins up 3-5 subagents in parallel rather than serially;
subagents use 3+ tools in parallel"; up to 90% wall-clock reduction. Up to 10+
subagents but only 3-5 in flight ⟹ **waves**.
Relevance (D3): the skill's "max N calls" conflates width with depth.

### F3.4 OpenAI: effort as enums + a hard tool-call ceiling.
Grade: V — developers.openai.com Responses API reference.
Detail: `reasoning.effort` ∈ {none, minimal, low, medium, high, xhigh, max},
default medium. `max_tool_calls` is a hard integer across all built-in tools;
"Any further attempts to call a tool by the model will be ignored."
Relevance (D3): **separate "effort" (posture) from "budget" (ceiling)** — the
skill's single `N calls` conflates them.

### F3.5 Google: two tiers differentiated by queries, tokens and **price**.
Grade: V — ai.google.dev/gemini-api/docs/deep-research. **Volatile** (preview rates).
Detail: base tier ~80 queries / ~250k in / ~60k out, **~$1-3**; Max tier up to
~160 queries / ~900k in / ~80k out, **~$3-7**. Default is explicitly adaptive:
"the agent autonomously determines how much reading and searching is necessary".
`collaborative_planning` defaults false.
Relevance (D3): express tiers as (queries, tokens, $), and mark volatile.

### F3.6 Anthropic: effort is a **behavioural signal, not a token budget**.
Grade: V — platform.claude.com/docs/en/build-with-claude/effort.
Detail: "Effort is a behavioral signal, not a strict token budget. At lower effort
levels, Claude still thinks on sufficiently difficult problems." Lower effort
"combine[s] multiple operations into fewer tool calls", "make[s] fewer tool calls",
"proceed[s] directly to action without preamble". Published guidance that **`low`
is the recommended effort for subagents**.
Relevance (D3): the direct antithesis to F3.4. Gives a defensible middle: declare
the posture, let the worker allocate, keep the cap as a runaway guard only.

### F3.7 No vendor other than Anthropic publishes agent counts; no vendor publishes
a numeric stopping threshold.
Grade: V (searched) / `?` for the threshold.
Relevance: the skill cannot copy an agent-count ladder from OpenAI or Google, and
cannot cite a threshold for its stop rule.

## Fixed phases vs adaptive — the core of D2

### F3.8 Anthropic's own guidance ranks **workflows above agents** where the task permits.
Grade: V — anthropic.com/research/building-effective-agents (page notes it is stale
since Dec 2024).
Detail: "we recommend finding the simplest solution possible"; "Workflows offer
predictability and consistency for well-defined tasks". Agents need "stopping
conditions (such as a maximum number of iterations)".
Relevance (D2): the defence of keeping a fixed phase flow.

### F3.9 The strongest published antithesis, from the same vendor, is scoped to research:
> "A linear, one-shot pipeline cannot handle these tasks."
Grade: V — multi-agent research system post.
Detail: "You can't hardcode a fixed path for exploring complex topics … the process
is inherently dynamic and path-dependent"; the substitute loop can "create
additional subagents or refine its strategy" after synthesis.
Relevance (D2): read precisely, it attacks **one-shot**, not **phased**. A protocol
whose transitions are finding-gated is not one-shot. **But** the skill has no step
permitting a revisit of the workstream split — that gap is real.

### F3.10 Practitioner counter-position: parallel subagents are fragile; single-threaded preferred.
Grade: R — cognition.com/blog/dont-build-multi-agents + 2026 revision.
Detail: "Actions carry implicit decisions, and conflicting decisions carry bad
results". 2026 revision lands where the skill already is: "multiple agents
contribute intelligence to a task while writes stay single-threaded"; "most
multi-agent setups in the world are limited to 'readonly' subagents".
Relevance (D2/D4): validates parent-only synthesis. Grade R (one worked example,
no benchmark; the later post partially retracts the earlier).

### F3.11 STORM ablation: the **outline stage** is load-bearing, the perspective layer is not.
Grade: V — arXiv 2402.14207.
Detail: removing the outline drops ROUGE-1 45.82 → 26.77 (−41.6% relative).
Removing perspectives: GPT-4 heading recall 92.73 → 92.39 (~no change).
Task is Wikipedia-style article writing; **no agentic/interleaved baseline**, so
it says nothing about phase sequence.
Relevance (D2): the *plan* is validated as the highest-value stage; **richer
planning is not**.

### F3.12 Plan-then-execute is ~5x cheaper than interleaved.
Grade: V — arXiv 2305.18323 (ReWOO).
Detail: HotpotQA ReWOO 1,986 tokens vs ReAct 9,795 (4.93x); cost $3.97 vs $19.59
per 1k queries. Caveat: the abstract's "+4%" is ~1.6 absolute points (≈3.9%
relative); the body separately reports +4.4% absolute averaged over six benchmarks
— **two different quantities, do not conflate**. Internal inconsistency: ReAct
HotpotQA cost $19.59/1k in the main table vs $21.29/1k in the tool-failure table.

### F3.13 **ReWOO's own limitations section concedes plan-first degenerates when the
environment is unknown** — the planner must enumerate all candidate plans, and its
step count equals the worst case of observation-dependent reasoning.
Grade: V — arXiv 2305.18323, limitations.
Relevance (D2): **decisive for the skill.** A decision study *is* an unknown-
environment task. Correct reading: plan the **question set** up front; keep
observation-driven re-planning. This is the strongest single argument against a
rigid five-phase flow.

### F3.14 LLMCompiler: the dichotomy is false — plan-as-DAG **with** a replanning loop.
Grade: V — arXiv 2312.04511.
Detail: up to 3.7x latency, 6.7x cost vs ReAct (peaks on Movie Rec, not HotpotQA).
Failure attribution on ParallelQA: **Planner 8%**, Executor 64%, final output 28%.
Relevance (D2): the skill's checkpoint phase *is* the replanning loop; the plan is
rarely the failure — execution and synthesis are. Steer effort at synthesis.

## Stopping criteria

### F3.15 Formal budget-aware stopping exists as value-of-information action selection
with an explicit budget penalty — not a heuristic "two dry searches" rule.
Grade: V — arXiv 2605.05701.
Detail: scores {Search, Decompose, Answer} by u/(d+ε) with a budget-dependent
penalty "positive for Search and Decompose under tight budgets". Ablation: the
budget-dependent penalty "provides the main performance gain". Evaluated on
multi-hop QA only; no numeric threshold quoted.
Relevance (D3): the skill's stop rule is a hand-rolled proxy for a defined quantity.

### F3.16 An implementable stop signal that does not trust the agent's self-assessment:
stagnation when `Jaccard(query) ≥ τ_J AND unique-passage-rate ≤ τ_U` for p rounds.
Grade: V — arXiv 2605.07042.
Detail: low UPR means "the current search hypothesis has run dry". Also: "programmatic
heuristics are reliable and more performant" than asking the LLM to notice its own
stagnation. Marginal-value pruning elsewhere cuts tokens up to 73%
(EMNLP 2026 Findings 2026.findings-emnlp.2218) and "pruning effectiveness depends
more on where pruning is applied than on the specific scoring rule: early pruning
yields the largest end-to-end savings".
Caveat: τ_J, τ_U, p not quoted in retrieved text.

### F3.17 A shipped product reserves budget for synthesis and records a stop reason —
because unconstrained retrieval starves the write-up.
Grade: R — docs.krawl.sh (third-party product, not a standard).
Detail: halts when `spent ≥ max_cost − synthesis_reserve`; machine-readable
`stop_reason` ∈ {budget_ceiling_reached, synthesis_reserve_reached,
wall_time_reached, search_limit_reached}.
Relevance (D3/D4): **the failure the skill's `max N calls` does not guard** — spend
the whole budget on evidence and synthesis gets nothing. Adopt the reserve.

### F3.18 The missing ceiling on any effort ladder: per-step reliability ~0.61 compounds
geometrically, and every model tested collapsed from near-ceiling to near-zero
within 16 agentic steps.
Grade: V — arXiv 2609.01660; Ord 2505.05115.
Detail: r=0.61 ⟹ 0.42 at 8 steps, 0.33 at 20, 0.24 at 100. "every model tested,
including widely deployed systems, falls from near-perfect success to near zero
within sixteen steps." Per-step accuracy falls 0.58 → 0.44 across a trajectory.
**Cause is step count, not context length**: bounding the context "steepens decay
rather than easing it (logit slope −0.69 vs −0.44)" — so naive context truncation
as cost control is counterproductive. Authors flag synthetic tasks and an
incomplete longest-horizon condition, so the collapse is a lower bound.
Relevance (D3): **cap a single worker's step count and split work rather than
extending a run**; and do not use context truncation as the effort mechanism.

## Gaps

- **No controlled head-to-head of a fixed-phase protocol against an adaptive agent
  on a decision-research task.** Every quantitative comparison found is multi-hop QA
  or Wikipedia writing. The claim that the skill's five phases cost or save anything
  is **unevidenced in both directions**.
- **No numeric threshold for a marginal-value or stagnation rule** anywhere,
  including from vendors. Needs paper appendices.
- **STORM's perspective-layer contribution unresolved** — the *p* markers test
  against baselines, not against its own ablations.
- **Unresolved conflict**: F3.2 (multi-agent +90.2%) vs F3.10 (parallel subagents
  fragile). Both vendor practitioner claims, no shared benchmark. The reconciliation
  ("fan out reads, serialise writes") is *my inference*, not a published result.
- Not attempted: standards-body guidance on research-record retention.