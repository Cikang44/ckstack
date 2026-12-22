---
name: prd-to-spec
description: Turn a PRD or product intent into falsifiable, numbered requirements with a check and a scenario each. Use before any design or implementation work, or when a requirement cannot be tested and needs rewriting.
---

# PRD → spec

Turn intent into requirements a machine can check and a human can falsify.

**Tier 3 only** (see `prd-pipeline`, Tiers). Tier 2 writes a one-paragraph spec directly, carrying
its `FR-NNN` id and `check:`, without a run of this skill. Tier 1 carries the same id in its issue.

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
2. **Plain present tense.** Write the behaviour as a statement: "The system persists the theme per
   account", not "The system SHALL persist…". No normative keyword is required; the check carries
   the force, and `chain.py` no longer reads for `SHALL`.
3. **Every requirement gets a `check:`.** One of:
   - a shell command or test name — the preferred form;
   - `human-verified: <what a person must look at>` — a *deliberate* human gate.
   There is no third option. A requirement without a check is a wish.
4. **Every requirement gets a `Scenario:`.** `Given/When/Then`, three to five steps, **asserting
   on observable output**. Never on internal state or a database row — that is the thing you are
   free to change.
5. **Conditionals are a Scenario, not a syntax.** Put the trigger in the `Given`/`When` of the
   scenario and the response in its `Then`. There is no separate conditional grammar: EARS adds a
   second notation for a case a scenario already states, and it is not used here.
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
   An open decision also gives `recommend:`, naming one of its options, and `reason:`, why that
   option. The factory proposes; the owner answers. A decided decision carries `decided:` instead.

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
# chain.py ships inside the prd-pipeline skill. Resolve it: first the sibling of this skill, with
# SKILL_BASE set to the "Base directory for this skill" the host printed when it loaded this skill;
# then the usual install roots. Set CKSTACK_SKILLS to the skills/ dir of a checkout elsewhere.
C="${CKSTACK_SKILLS:-}/prd-pipeline/scripts/chain.py"
[ -f "$C" ] || C="${SKILL_BASE:-}/../prd-pipeline/scripts/chain.py"
[ -f "$C" ] || C=$(ls ~/.agents/skills/prd-pipeline/scripts/chain.py \
                     ~/.claude/skills/prd-pipeline/scripts/chain.py 2>/dev/null | head -1)
[ -f "$C" ] || { echo "prd-pipeline skill not installed; set CKSTACK_SKILLS or SKILL_BASE" >&2; exit 2; }
"$C" spec specs/<feature>
```

Exit 0 is necessary, not sufficient. Then reread for the three things a linter cannot see:

- **Does every requirement have an observable outcome?** If you cannot write the `Then` step, the
  requirement is not ready.
- **Is anything in the spec actually a design decision?** Move it to `plan.md`.
- **Would a competent engineer disagree about what a requirement means?** If yes, it is ambiguous;
  split it or mark it.

## Run rules: how this stage runs

The run rules — trigger, states, labels, the command table, the comment convention and
who may write — are identical at every stage and are defined once, in [factory-router](../factory-router/SKILL.md#run-rules). Read them there; do not restate them.

Stage-specific, and only what differs at this stage: nothing. Producing a spec changes no run
behaviour.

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
  - **FR-001** The system persists ...
    - check: `<command>` | human-verified: <what>
    - Scenario: <name>
      - Given ...
      - When ...
      - Then ...
```

Next stage: `spec-to-plan`.