---
name: prd-pipeline
description: Reference for the PRD → spec → plan → tasks chain and the chain validator. Use when a task spans more than one artefact stage, when deciding which stage skill applies, or when running chain.py.
---

# The PRD pipeline

Four artefacts, four skills, four gates. Each stage skill is loaded on its own; this file is
the map and the shared tool reference.

## Why four and not one

The stages differ in **stability**, and that is the whole design. Intent changes rarely, design
changes constantly, tasks are disposable. Merging them means the most volatile content (how) sits
inside the most stable document (what), so every implementation change edits the requirement
record and drags it toward staleness.

This is not a preference. An arXiv study of spec-driven development (arXiv 2608.25202) reports that
implementation detail may help an agent while also making a spec prone to decay; and the four shipped
toolchains examined all converged on requirements / design / tasks plus a separate always-on
invariants file.

No toolchain emits a requirements traceability matrix, so traceability is **our job**, not the
tool's: it is `chain.py trace`.

## The stages

| | Skill | Consumes | Produces | Gate |
|---|---|---|---|---|
| 1 | `prd-to-spec` | PRD (free prose, from anyone) | `spec.md` | human reads requirements only |
| 2 | `spec-to-plan` | `spec.md` | `plan.md` | complete backward coverage |
| 3 | `plan-to-tasks` | `plan.md` | `tasks.md` + tracker items | one reviewer-sized unit each |
| 4 | `tasks-to-mvp` | `tasks.md` | merged code | required CI check |

Load the one for the boundary you are crossing. Do not load all four to make a small change.

## Tiers: which stages run is decided by blast radius

The four stages above are **tier 3** (staged) machinery. Most work does not need them. `ck-ship` owns
the tier table, the cadence and the gate for each tier; this section says only which stages a tier
runs.

| Tier | Runs | Why |
|---|---|---|
| 1 Continuous | `ck-ship` only; the framed issue is the artefact, carrying its `FR-NNN` id | the oracle test names the id, so the change stays traceable |
| 2 Batched | `ck-ship`, with a one-paragraph spec that carries its `FR-NNN` id and `check:` | shared code needs a written intent, not a chain |
| 3 Staged | `prd-authoring` → `prd-to-spec` → `spec-to-plan` → `plan-to-tasks` → `tasks-to-mvp`, with `chain.py` | payments, auth, migrations and anything a regulator reads |

Move up by blast radius, never down because a diff is small: a 30-line change to a payment path is
tier 3. The batch bound (under ~400 changed lines) sizes a unit of work inside a tier. It never
selects a tier. Pick the tier in writing, on the item, before starting.

## Artefact shape

Every tier keeps its ids. At tier 3 the three files below live under `specs/<feature>/` and share one
convention: `- **ID** statement`, then indented `key: value` attributes, then an optional `Scenario:`
block. Tiers 1 and 2 carry the same `FR-NNN` id in the issue or the paragraph.

```markdown
- **FR-001** The system persists the theme choice per user account.
  - check: `npm test -- theme.persistence`
  - Scenario: persistence
    - Given a signed-in user who chose dark
    - When they sign in from a new device
    - Then the interface renders dark
```

| Artefact | Ids | Required attributes |
|---|---|---|
| `spec.md` | `FR-NNN` | `check:`, a `Scenario:` |
| `spec.md`, open decisions | `DEC-NNN` | `disposition:` (`human`, `researcher` or `study`), `owner:`, `options:` (two or more, `;`-separated), `recommend:` (one of the options) and `reason:` (why), `affects: FR-…`; `study:` and `cost:` when the disposition is `study`. A decided decision carries `decided:` instead and needs no `recommend:` or `reason:` |
| `plan.md` | `S-NNN` | `satisfies: FR-…`, `files:`, `check:` |
| `tasks.md` | `T-NNN` | `step: S-…`, `files:`, `check:` |

Requirements are plain present-tense statements. No normative keyword is required: `chain.py`
does not read one, and a requirement's force comes from its `check:`.

## Validation

```bash
# chain.py ships inside the prd-pipeline skill. Resolve it: first the sibling of this skill, with
# SKILL_BASE set to the "Base directory for this skill" the host printed when it loaded this skill;
# then the usual install roots. Set CKSTACK_SKILLS to the skills/ dir of a checkout elsewhere.
C="${CKSTACK_SKILLS:-}/prd-pipeline/scripts/chain.py"
[ -f "$C" ] || C="${SKILL_BASE:-}/../prd-pipeline/scripts/chain.py"
[ -f "$C" ] || C=$(ls ~/.agents/skills/prd-pipeline/scripts/chain.py \
                     ~/.claude/skills/prd-pipeline/scripts/chain.py 2>/dev/null | head -1)
[ -f "$C" ] || { echo "prd-pipeline skill not installed; set CKSTACK_SKILLS or SKILL_BASE" >&2; exit 2; }
$C spec  specs/<feature>   # requirements well-formed
$C plan  specs/<feature>   # every step answers a real requirement; every requirement has a step
$C tasks specs/<feature>   # every task lands on a real step; every step has a task
$C trace specs/<feature>   # the full matrix, requirement → step → task → check
$C lock  specs/<feature>   # record a digest of each requirement's text; commit spec.lock
```

`lock` exists because `trace` can only see ids. Rewrite a requirement's text while keeping its id
and every downstream artefact still looks traced — the plan still claims to satisfy it, and it is
wrong. `spec.lock` stores a digest of each requirement's statement plus its checks, so `trace`
fails with `requirement text changed since spec.lock` when the meaning moves. Run `lock` when the
spec is approved and commit it.

`lock` **refuses** to overwrite a changed requirement: re-locking silently would erase the only
evidence that anything moved. After a human approves the change, re-lock with
`chain.py lock specs/<feature> --accept-change`, which states in its output exactly which ids it
accepted. See the `spec-evolution` skill for the delta and invalidation procedure that should come
between those two steps.

Exit 1 blocks the handoff. `trace` is the only verb that reads all three, and the only one that
proves nothing was silently dropped in either direction.

## Routing: which stage runs next

`scripts/route.py` reads a feature's artefacts and says which stage runs next, or asks a human. For the
artefact gates it calls `chain.py`'s own checks, and it adds routing rules of its own, which are not gates.
The `factory-router` skill lists those rules. A study request always asks a human, and the router never
invokes a skill itself. The entry point is the `factory-router` skill (`skills/factory-router/`),
which documents the command and what to do with each answer.

## The two failure modes this chain exists to prevent

**Backward loss.** A requirement nobody planned. The requirement survives in `spec.md`, the
build ships without it, and nobody notices because there is no step to be missing. `plan` and
`trace` fail on this.

**Forward loss.** A task that traces to nothing. The agent implements something plausible, review
cannot connect it to a requirement, and it lands because it looks fine. `tasks` fails on this.

Both are silent without a validator, which is why one exists.

## What not to write

Do not write an SRS document. ISO/IEC/IEEE 29148 requires the *content* of four requirement
items — unique identifiers, normative force, verification method, traceability — and explicitly
permits "no physical documentation, so long as required content is easily available and logically
organized". The content is mandatory; the document is not.

## Conductor: how this stage runs

The conductor's behaviour is the same at every stage: the trigger, one run per item, the command
table, the comment convention, and who may write. It is defined once, in the `conductor` skill
(`skills/conductor/SKILL.md`). Read it there; do not restate it.

Stage-specific, and only what differs here: the stage's output is a file in the repository
(`spec.md`, `plan.md` or `tasks.md`), referenced from the item by path (invariant C9).

## The size-based fast lane is retired

The old rule skipped stages 2 and 3 for any change under ~100 lines or a single file. The cost
argument was right: the chain adds review passes a typo does not need. The selector was wrong. Size
does not measure what a change can break, so a small change to a payment path would have skipped
the gates it needs. Tier decides ceremony now (see Tiers above), and `ck-ship` runs tier 1 with its
oracle gate.