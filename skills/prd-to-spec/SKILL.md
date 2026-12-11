---
name: prd-to-spec
description: Turn a PRD or product intent into falsifiable, numbered requirements with a check and a scenario each. Use before any design or implementation work, or when a requirement cannot be tested and needs rewriting.
---

# PRD → spec

Turn intent into requirements a machine can check and a human can falsify.

**Ends with:** `specs/<feature>/spec.md` that passes `chain.py spec`, and a human who has read
the requirement list — not the plan.

## What you receive

A PRD: prose, probably unordered, possibly half a page. It answers *why* and *for whom*. It does
not answer *what must be true*, which is what you are producing.

If there is no PRD, stop. A spec written from an agent's guess at intent is the most expensive
kind of wrong: it is precise about the wrong thing.

## The transform

Each PRD sentence becomes one of four things. Deciding which is the skill:

| PRD says | Becomes |
|---|---|
| a user need or behaviour | a requirement (`FR-NNN`) |
| a constraint (compliance, platform, budget) | a requirement, usually with `human-verified` |
| a quality expectation ("fast", "secure") | a named NFR slot with a measurable target |
| a wish with no observable outcome | a `[NEEDS CLARIFICATION]`, not a requirement |

That last row is the discipline. "The UI should feel responsive" has no observable outcome until
someone picks a number; inventing one is worse than marking it unknown, because the invented
number becomes a requirement nobody agreed to.

## Rules

1. **One numbered statement per requirement.** Without an id, a review finding cannot cite what it
   violates, and traceability is impossible downstream.
2. **Uppercase `SHALL` or `MUST`.** Lowercase is non-normative (RFC 8174). But do not spray them:
   RFC 2119 reserves imperatives for interoperation and harm-limiting, not for imposing style. A
   spec where every line is MUST has no strong lines.
3. **Every requirement gets a `check:`.** One of:
   - a shell command or test name — the preferred form;
   - `human-verified: <what a person must look at>` — a *deliberate* human gate.
   There is no third option. A requirement without a check is a wish.
4. **Every requirement gets a `Scenario:`.** `Given/When/Then`, three to five steps, **asserting
   on observable output**. Never on internal state or a database row — that is the thing you are
   free to change.
5. **Conditional requirements use EARS.** `WHEN <trigger> the system SHALL <response>`, one
   trigger at most. Do not use EARS for unconditional requirements; it adds noise without
   removing ambiguity.
6. **NFRs get named slots.** Pick three to five quality characteristics (security, performance
   efficiency, reliability, maintainability…) and write a requirement under each, or state
   "not applicable — <reason>". An open "Non-functional requirements" heading is where agents
   write nothing at all.
7. **Unknowns are inline and blocking.** `[NEEDS CLARIFICATION: DEC-nnn <question>]`, always closed
   with `]`. Each one is a question for the human at the gate; never resolve one by guessing. Each
   one cites an item under `## Open decisions` (rule 8).
8. **Every open decision has a disposition.** Each `DEC-nnn` item gives the question, at least two
   options separated by `;`, `owner:` (the role that answers it), `affects: FR-…` (the requirements
   it touches), and `disposition:`. The disposition is `human`, `researcher`, or `study`. A `study`
   disposition also gives `study:` (the tracker key and number of an existing study) and `cost:`
   (a number and a unit, such as `20 calls`). An agent never starts a study; the owner decides.

## What belongs in the spec, and what does not

**In:** behaviour, observable outcomes, constraints, quality targets, verification method.

**Out:** file names, libraries, schema shapes, function signatures, step ordering. That is design,
and it belongs in `plan.md` — precisely so it can be rewritten without touching requirements.

This separation is the whole reason the chain has separate artefacts. Implementation detail helps
an agent but is what makes a spec go stale; keeping it in `plan.md` localises the decay.

## Sizing

One spec per feature, not per screen or per ticket. A feature is the unit a human can accept or
reject as a whole. If the spec needs more than roughly fifteen requirements, it is two features.

## Self-check before handoff

```bash
python3 ~/.agents/skills/prd-pipeline/scripts/chain.py spec specs/<feature>
```

Exit 0 is necessary, not sufficient. Then reread for the three things a linter cannot see:

- **Does every requirement have an observable outcome?** If you cannot write the `Then` step, the
  requirement is not ready.
- **Is anything in the spec actually a design decision?** Move it to `plan.md`.
- **Would a competent engineer disagree about what a requirement means?** If yes, it is ambiguous;
  split it or mark it.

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

Give the human **the requirement list and the open-decisions list**. Not the plan, not your
reasoning, not the research. The decisions list is not research: it is each question, its options,
the cost of a study if one is proposed, and its disposition. The gate is cheap because it is narrow:
they are checking that what will be built is what they meant, and that every open question has an
owner and a disposition. Asking them to review prose about prose is the failure mode this stage
exists to avoid.

Questions to put to them:

1. Is anything here not what you meant?
2. Is anything here that you did not ask for? (scope escape)
3. Do the `human-verified` checks match what you are willing to personally verify?
4. Is each open decision's disposition right, and is a study worth its cost where one is proposed?

## Output contract

```
specs/<feature>/spec.md
  - **FR-001** The system SHALL ...
    - check: `<command>` | human-verified: <what>
    - Scenario: <name>
      - Given ...
      - When ...
      - Then ...
```

Next stage: `spec-to-plan`.