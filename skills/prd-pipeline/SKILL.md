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

This is not a preference. The largest empirical study of spec-driven development found the
property that makes a spec useful to an agent — implementation detail — is the same property that
makes it decay; and the four shipped toolchains examined all converged on requirements / design /
tasks plus a separate always-on invariants file.

No toolchain emits a requirements traceability matrix, so traceability is **our job**, not the
tool's: it is `chain.py trace`.

## The stages

| | Skill | Consumes | Produces | Gate |
|---|---|---|---|---|
| 1 | `prd-to-spec` | PRD (free prose, from anyone) | `spec.md` | human reads requirements only |
| 2 | `spec-to-plan` | `spec.md` | `plan.md` | complete backward coverage |
| 3 | `plan-to-tasks` | `plan.md` | `tasks.md` + Plane sub-issues | one reviewer-sized unit each |
| 4 | `tasks-to-mvp` | `tasks.md` | merged code | required CI check |

Load the one for the boundary you are crossing. Do not load all four to make a small change — use
the fast lane in `tasks-to-mvp` instead.

## Artefact shape

All three files live under `specs/<feature>/` and share one convention: `- **ID** statement`, then
indented `key: value` attributes, then an optional `Scenario:` block.

```markdown
- **FR-001** The system SHALL persist the theme choice per user account.
  - check: `npm test -- theme.persistence`
  - Scenario: persistence
    - Given a signed-in user who chose dark
    - When they sign in from a new device
    - Then the interface renders dark
```

| Artefact | Ids | Required attributes |
|---|---|---|
| `spec.md` | `FR-NNN` | `check:`, a `Scenario:` |
| `spec.md`, open decisions | `DEC-NNN` | `disposition:` (`human`, `researcher` or `study`), `owner:`, `options:` (two or more, `;`-separated), `affects: FR-…`; `study:` and `cost:` when the disposition is `study` |
| `plan.md` | `S-NNN` | `satisfies: FR-…`, `files:`, `check:` |
| `tasks.md` | `T-NNN` | `step: S-…`, `files:`, `check:` |

Requirements use uppercase `SHALL`/`MUST` only: RFC 8174 makes lowercase non-normative, so a
lowercase imperative is a sentence, not a requirement. Use them sparingly — RFC 2119 reserves
imperatives for interoperation and harm-limiting, not for imposing style.

## Validation

```bash
C=~/.agents/skills/prd-pipeline/scripts/chain.py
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

## Where Plane fits each stage

Each stage skill carries its own "Plane and Paseo" section, adapted to what that stage can actually
do. The facts are the same everywhere and verified against `paseo-plane` at commit `1979f80`:

- a run triggers on an eligible **state or** a `label_trigger` label, and a comment bypasses the
  state gate;
- the conductor writes `running`, `blocked` and `done`; a distinct `review` state is promised but
  needs someone to create it in Plane, because the bot cannot;
- the board is a projection of run state, not the record of it — the record is the item's comment
  thread plus the run ledger;
- `plane_ask` for a question, `plane_research` for a topic, `plane_run` only for code.

Do not copy this list into a stage skill. Adapt the one file that owns the fine detail.

## Fast lane

Change under ~100 lines or a single file: skip stages 2 and 3. Write a short requirement in the
work item, execute, verify, human merge. The chain costs roughly two extra review passes and is
not worth spending on a typo. Pick the lane in writing, on the item, before starting.