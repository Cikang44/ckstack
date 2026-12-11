---
name: prd-authoring
description: Write the one-page PRD that prd-to-spec consumes — problem, graded success measures, explicit non-goals with reasons, and owned open decisions. Use before requirements exist, or when a PRD cannot be turned into falsifiable requirements.
---

# PRD authoring

Produce the artefact the chain consumes: enough intent to derive requirements from, and no
requirements themselves.

**Ends with:** a one-page PRD that satisfies the readiness test below, and a reader who can restate
the problem without listing features.

## The division of labour

The PRD states **intent**. The spec states **obligations**. Four independent frameworks agree on
this boundary, and one of them enforces it mechanically: BMAD's own PRD template *forbids* `FR` and
`REQ` id prefixes, because a PRD that numbers requirements has already become a spec.

So: no file names, no libraries, no numbered requirement list, no acceptance criteria. If you find
yourself writing "the system shall", you are in the wrong artefact — hand off to `prd-to-spec`.

## Sections: mandatory, optional, banned

| | Section | Why |
|---|---|---|
| **Mandatory** | Problem and who has it | The only thing that justifies work; testable by whether a reader can restate it |
| **Mandatory** | Success measures with bands | Without a target, "done" is an opinion |
| **Mandatory** | Scope and non-goals | The check `tasks-to-mvp` runs before shipping |
| **Mandatory** | Open decisions, each with an owner and date | Unowned decisions become invented requirements |
| Optional | Constraints and invariants | Only the ones that bind the build |
| Optional | A customer narrative (one paragraph) | Useful when the problem is abstract |
| Optional | Competitive differentiation | **Only if it changes what you build** |
| **Banned** | Numbered requirements, acceptance criteria | That is the spec |
| **Banned** | Implementation detail | That is the plan |
| **Banned** | TAM, pricing, revenue modelling | A different document; it does not change the build |

## Writing the problem

One paragraph, in a user's terms. Then the test:

> Can a competent reader restate the problem **without listing features**?

If they can only restate it as "build X", the problem is still a solution in disguise. Ask what
breaks for the user today.

## Writing success measures

Not a metric — a **measure**: goal → signal → ratio → baseline → bands → observation point.

| Part | Rule | Example |
|---|---|---|
| Goal | What outcome, for whom | Operators clear the delete queue faster |
| Signal | Observable behaviour, not a proxy you control | Median time from request to confirmation |
| Metric | **A ratio or per-user average, never a raw count** | p50 seconds per request |
| Baseline | The number today | 42 s |
| Bands | Passable / Good / Excellent | 30 s / 15 s / 8 s |
| Observation | Where it is measured, and when | Production telemetry, weekly, from day 7 |

Three things carry the weight:

1. **At least one measure checkable at MVP.** A measure that needs a year of retention validates
   nothing before you ship.
2. **One counter-measure with a floor.** Every speed measure has a correctness or safety twin.
   "Faster deletion" without "zero unrecoverable deletions" is an invitation.
3. **Bands, not single numbers.** A single target invites gaming to the line; bands make "shipped
   and acceptable" distinguishable from "shipped and excellent".

A raw count ("100 users") is not a success measure — it is a forecast. It says nothing about
whether the product worked.

## Writing non-goals

`Out of scope: mobile` is untestable and will be ignored. Write each non-goal as three parts:

```markdown
### Non-goal: bulk import
- **Excluded:** importing more than one record at a time.
- **Reason:** the MVP audience creates under ten records by hand; import is a migration problem.
- **Would return if:** any pilot user needs to migrate a dataset over 100 records.
```

The third line is what makes it a decision rather than a wish. Group them in three buckets —
**in this version / later / never** — because "later" and "never" get confused and "later" quietly
becomes now.

Be honest about the evidence: no study shows that writing non-goals reduces scope creep. What is
true is narrower and still sufficient — the largest study of scope creep found poor scope
management implicated in 82% of cases, and the PRD is where scope management is written down. The
non-goals' measured use is downstream: `tasks-to-mvp` checks the built thing against them.

## Readiness test

Hand off to `prd-to-spec` only when all five hold:

1. **Problem restatable** without listing features.
2. **Success measures** agreed, graded, and at least one checkable at MVP.
3. **Invariants and shared concepts settled** — the things that would corner you later. If the
   first epic's design would invalidate the second's, this is not settled.
4. **Every deferred decision has an owner, a date, and a disposition:** `human`, `researcher` or
   `study`. A `study` disposition also carries a rough cost, in a number and a unit. An unowned
   decision becomes an invented requirement at the first ambiguity. `prd-to-spec` and `chain.py spec`
   enforce the same format later, so an incomplete decision is caught here first.
5. **First slice chosen.** Not the whole plan — the first thing worth building.

Length is a by-product, not a criterion. One page is the target because the reader is a human who
will not read three; BMAD's corresponding bound is ~2,000 words per document level. Do not pad to a
section count, and do not treat optional sections as a checklist — the readiness test says "ready to
slice", not "complete".

## Anti-patterns

| Anti-pattern | Why it fails |
|---|---|
| Requirements in the PRD | Two artefacts compete to be authoritative; they diverge |
| "Users want a faster experience" | No signal, no baseline, unfalsifiable |
| Raw-count targets | A forecast dressed as a measure; nothing to check at MVP |
| `Out of scope: X` with no reason | Nobody can judge a later request against it |
| No counter-measure | Optimization runs straight at the failure you did not name |
| A 12-page PRD | The reader stops; the spec author guesses from page 2 |
| Optional sections treated as required | You get boilerplate, not intent |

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

## Handoff

To `prd-to-spec`, give the PRD **and** the answers to two questions:

1. Which of these statements is a constraint rather than a goal? (constraints become requirements
   with `human-verified` checks)
2. Which open decisions are blocking, and who decides?

Give the spec author nothing else. No design, no file layout, no proposed requirements — those are
the next two artefacts' jobs, and pre-empting them is how a PRD quietly becomes a spec.