---
name: review-spec-plan
description: Review a spec.md or plan.md for defect classes a linter cannot see, using the 29148 characteristics and an IEEE-1028-shaped output contract. Use after prd-to-spec or spec-to-plan produces an artefact, before a human approves it.
---

# Reviewing a spec and a plan

Find what the linter cannot. `chain.py` already proves the artefact is *well-formed*; your job is
whether it is *right*.

**This skill covers `spec.md` and `plan.md` only.** Code review is a different skill with a
different contract.

## What is already checked — do not repeat it

`chain.py` exits 1 on: missing uppercase `SHALL`/`MUST`, missing `check:`, duplicate ids, unclosed
`[NEEDS CLARIFICATION]`, a step satisfying a non-existent `FR`, orphan steps in both directions,
and missing `tasks` coverage. It now also *advises* on 29148 §5.2.7 ambiguous constructs and on
multiple `SHALL`s in one statement.

If `chain.py` fails, stop. Reviewing a malformed artefact wastes the pass.

## Context you should have — and should not

**Give the reviewer:** the PRD, `spec.md`, `plan.md`, and the project's own vocabulary
(domain terms already used elsewhere in the repo).

**Withhold:** the author's rationale, the chat that produced the artefact, and the author's
self-assessment.

The asymmetry is deliberate and now evidence-backed. A 108-participant RCT found **no significant
anchoring** in peer review, so "isolation prevents anchoring" is not a claim you can make. What
*is* measured: adding project context to an LLM reviewer moved precision from 0.57 to 0.75 and cut
false positives by 42%, with recall flat. So withhold the *argument*, never the *context*.

Self-preference is the one isolation rationale with a measurement behind it: a reviewer that
recognises its own output favours it. Use a genuinely different vendor where you can. Note that a
check comparing only `provider/model` is satisfied by two models from the same vendor — which is
where self-preference lives — so treat a same-family reviewer as a second opinion, not an
independent one. Either way, do not pretend context starvation is a virtue.

## Pass 1 — each requirement against 29148 §5.2.5

Nine characteristics, quoted from the standard. For each requirement, ask in this order. Stop at
the first failure; a requirement that is not Singular cannot be judged Unambiguous.

| Characteristic | The question | Typical failure |
|---|---|---|
| **Necessary** | Is there a stakeholder need this serves, and is it still live? | Carried over from a template; nobody asked for it |
| **Appropriate** | Does the detail match the level, without constraining architecture or design? | Names a table, library, or file — that is `plan.md` |
| **Unambiguous** | Can it be read one way only? | "fast", "easy", "all", "as appropriate" |
| **Complete** | Does it state the need without needing other information? | Depends on a term defined nowhere |
| **Singular** | Exactly one capability, characteristic, constraint or quality? | "…and be easy to use" welded onto a latency requirement |
| **Feasible** | Realisable within cost, schedule and technical constraints at acceptable risk? | A requirement that implies an unbounded budget |
| **Verifiable** | Can realisation be *proven*, ideally measured? | The `check:` proves a proxy, not the requirement |
| **Correct** | Does it accurately represent the need? | Precise about the wrong thing |
| **Conforming** | Does it follow the agreed template and terminology? | Invented vocabulary for an existing concept |

Report the characteristic by name. "Not Verifiable" tells the author what to fix; "vague" does not.

**The verifiability check is the one that matters most and is easiest to fake.** `check:` existing
is a structural fact. Whether it *proves* the requirement is judgement. Ask: if this command
passes but the requirement is violated, would anyone notice? A test that asserts the function
returns without throwing does not verify "persists the choice".

## Pass 2 — the set against 29148 §5.2.6

Individual well-formedness does not compose. Five set-level characteristics:

| Characteristic | The question |
|---|---|
| **Complete** | Is anything missing? Any `TBD`/`TBS`/`TBR` left? (Incompleteness is the most-cited critical RE problem in practice — 48% of 228 companies.) |
| **Consistent** | Unique, non-conflicting, non-overlapping; homogeneous units; one term, one meaning |
| **Feasible** | The set as a whole, including affordable |
| **Comprehensible** | Clear what the system does and how it relates to the larger whole |
| **Able to be validated** | Is it practicable that satisfying the set achieves the need? |

The high-yield moves here, in order:

1. **Pairwise conflict scan.** Two requirements that each make sense and are jointly impossible.
   Read them as a set, not a list.
2. **Term drift.** The same word used with two meanings across requirements — the single most
   common cause of "it passed review and was still wrong".
3. **Silent scope.** A requirement that is fine alone but adds capability the PRD never asked
   for. Check against the PRD's **non-goals**, which is what that section exists for.
4. **Coverage holes.** Read the PRD once more *after* the requirements, asking only: what did the
   PRD promise that no requirement carries?

## Pass 3 — the plan against the spec

`chain.py plan` proves every requirement has a step and every step resolves to a real requirement.
It cannot prove that the step **is the right step**. For each `satisfies:` entry:

> State the observable outcome of the step. State the outcome the requirement demands. If they
> are not the same sentence, the step does not satisfy it.

Then check the plan's own properties:

- **`files:` honesty.** A declared directory instead of paths means the step was not designed.
- **Ordering.** Does a step depend on one that comes later? Schema and interfaces should precede
  behaviour; behaviour precedes presentation.
- **Rollback.** Can this be undone if it ships broken? A plan with no reversal story is a plan
  with no failure mode.
- **Step size.** Will any step produce a diff over ~400 lines? Human review degrades sharply past
  that.

## Output contract

Follow the shape IEEE 1028 fixes for inspection output, because it is what makes findings
computable rather than conversational.

```json
{
  "artefact": "spec | plan",
  "pass": 1,
  "verdict": "accept | accept_with_rework | reinspect",
  "findings": [
    {
      "target": "FR-003",
      "class": "missing | extra | ambiguous | inconsistent | nonconforming | risk_prone | incorrect | unachievable | editorial",
      "severity": "catastrophic | critical | marginal | negligible",
      "characteristic": "Verifiable",
      "evidence": "quoted text from the artefact",
      "action": "the smallest edit that fixes it"
    }
  ],
  "withheld": ["author_rationale", "conversation"]
}
```

Rules:

- **Exactly one of three verdicts**, as 1028 specifies: `accept`, `accept_with_rework`
  (rework is verified, not re-reviewed), `reinspect`. A verdict with no findings and no rationale
  is not a verdict.
- **Every finding quotes the text it is about.** A finding you cannot quote is an impression.
- **`class` comes from the 1028 list**, not from a private vocabulary. That list is the shared one.
- **Detection, not resolution.** Name the smallest fix; do not rewrite the artefact. A reviewer
  that produces a replacement cannot be reviewed, and 1028 explicitly keeps the reviewer out of
  the resolution loop.
- **The author is never the reviewer.** Where a tool enforces this, it enforces a real bias.

## Failure modes, and what evidence says

| Temptation | What the evidence says |
|---|---|
| Flag every weak word | Weak words were a real defect in ~12% of occurrences; passive voice almost never. Lexicon hits are leads. |
| Trust precision | The reference smell detector ran 59% precision at 82% recall. Pattern tools ranged 0.41–0.68 precision. Expect to be wrong often. |
| Ask a general LLM to "review this spec" | Llama-2-70B judging 29148 characteristics: precision 0.50/0.13, recall 0.89/0.74 — it over-flags. GPT-4 replicates under-report instead. Both directions are common. |
| Zero-shot | Zero-shot defect prediction: recall 0.997 but precision 0.573. It finds everything and means nothing. Twenty human-validated examples lifted precision to ~0.68–0.97. |
| Skip examples | The single largest measured lever: 10 in-context demonstrations raised classification by 20.2%; 20 validated examples beat a fine-tuned BERT. **Examples are the calibration.** |
| Review specs instead of code | Reviewing the spec does not remove the need to review the code. Practitioners report this as "double review" and abandon the practice over it. Keep spec review cheap and narrow. |

## What is irreducibly human

You can assert these; you cannot verify them:

- **Necessary** and **Correct** — whether the need is real.
- **Appropriate** — whether a constraint smuggles design (judgement at the margin).
- **Consistent (semantic)** — whether two requirements conflict.
- **Verifiable** — whether the check proves the claim.
- **Scope** — whether something is in the PRD's non-goals.

Route these to the human as explicit questions rather than verdicts. A reviewer that asserts
"this is correct" about intent has overstepped and taught the human to stop reading.

## Plane and Paseo: how this stage actually runs

Verified against `paseo-plane` at commit `1979f80`, deployed 2026-12-07. Do not restate this
section in another skill — cite it.

**Trigger.** A run starts when the item is in one of the route's `from_state_ids` **or** carries
the route's `label_trigger` label. These are alternatives, not both. Comments are exempt from the
state gate (a comment payload carries no state), which is why a comment can steer a run while the
board shows nothing.

**States the conductor writes.** `running` (from groups `backlog`/`unstarted`), `review` (from
group `started`, written on the first round that sends findings back — never on an instant accept),
`blocked` (from `started`), `done` (from `started`). If the project has no distinct Review state,
`review` shares an id with `running` and the transition returns `already_in_target_state` — a clean
no-op, not a corruption. **The board cannot show "under review" until someone creates a distinct
state in Plane**; the bot lacks admin rights to create one.

**Labels.** `running`, `needs_input`, `failed`, `reviewing`. A label the project does not define is
silently skipped, so a missing `paseo:reviewing` means the projection logs
`effects.label_missing` and the board does not change. Check the log before assuming a label
applied.

**Commands**, via MCP tools on the `paseo-plane` server or the `/paseo` comment prefix:

| Need | Use | Never |
|---|---|---|
| a question | `plane_ask` (one turn, no worktree) | `plane_run` |
| research a topic | `plane_research` (planner + researchers, posts a finding) | researching in your own context |
| change code | `plane_run` (planner → worker → reviewer, worktree) | `plane_run` for a question |
| redirect a live run | `plane_steer` | starting a second run |
| stop | `plane_cancel` | deleting the item |

**Comment convention.** Every role turn posts one comment carrying
`[role:<role>][run:<id>][seq:<n>]` and a reference (`path:line`, commit sha). The full report stays
in the run ledger. Do not paste a report into a comment, and do not post one comment per step.

**Who writes what.** No role holds the Plane token. Every external write goes through the
conductor's outbox, idempotent by `external_id`. If you are a role, you return a report and stop.

**Artefact provenance.** The conductor does not know what a spec is. An artefact you produce —
`spec.md`, `plan.md`, a delta — must be written into the repository, and referenced from the item
by path. The item body belongs to the human who wrote the requirement.

## Order of work

29148 sequences analysis as: all individual characteristics, then all set characteristics, then
stakeholder validation — well-formedness before intent. Follow it, and add the plan pass last
because it needs a settled requirement set.

No study compares review orders, so this is a defensible default rather than a measured optimum.
If you find a cheaper order that catches the same defects, that is a finding.

## Rate

IEEE 1028 gives 2–3 pages per hour for a requirements inspection. Faster than that means you are
skimming, and a skim finds the lexically obvious defects only — the ones a linter now gets for
free.