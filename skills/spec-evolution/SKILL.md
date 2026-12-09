---
name: spec-evolution
description: Amend a requirement after plan and tasks exist, recording the change as a delta, invalidating exactly what depends on it, and proving nothing stale survives. Use when a requirement changes mid-flight, or before locking a spec that implementation has already started against.
---

# Spec evolution

A requirement that changes after tasks exist is normal. The failure is not the change — it is
silently keeping the plan, the tasks and the checks that were written for the old meaning.

**Ends with:** a delta recorded, dependent steps and tasks invalidated, `chain.py trace` green
against a re-locked spec.

## The one failure this prevents

`chain.py trace` keys on **ids**. Rewrite FR-001 to mean something else and every artefact still
looks traced: the plan still claims `satisfies: FR-001`, the tasks still point at their steps, and
the tool reports 100%. The build then ships the *old* behaviour under the *new* requirement's name.

That is why `spec.lock` exists: it stores a digest of each requirement's statement and checks, and
`trace` fails with `requirement text changed since spec.lock` when the meaning moves.

```bash
C=~/.agents/skills/prd-pipeline/scripts/chain.py
$C lock  specs/<feature>   # when the spec is approved — commit spec.lock
$C trace specs/<feature>   # fails if any requirement's text changed since the lock
```

## When to use a delta, and when to re-spec

| Change | Do |
|---|---|
| A requirement's meaning is refined, added, or withdrawn; the feature is still the same feature | **delta** (this skill) |
| The feature's intent changed, or >~30% of requirements move | **re-spec**: new `specs/<feature>/`, retire the old |
| Only wording, no change in what must be true | edit + re-lock |
| An implementation detail changed | not a requirement change — edit `plan.md` |

The test: **would any acceptance check have to be re-derived?** If yes it is a requirement change.
If only the prose got nicer, it is not.

## The delta

Four verbs, borrowed from the only toolchain that ships this, but keyed on **ids** rather than
names — name-keyed matching is the documented cause of a silent scenario loss when a requirement is
renamed.

```markdown
## MODIFIED Requirements

### FR-001 — account deletion
- check: `npm test -- delete.grace-period`
- Scenario: deletion is deferred
  - Given an active account
  - When the operator requests deletion
  - Then the account is archived for 30 days before removal

## ADDED Requirements
### FR-014 — archive retrieval
...

## REMOVED Requirements
### FR-009 — immediate purge
- reason: superseded by FR-001's grace period
- retires_check: `npm test -- purge`

## RENAMED Requirements
### FR-011 → FR-011
- note: title only; body unchanged
```

Rules:

1. **MODIFIED carries the complete replacement block.** A partial patch produces a requirement
   whose text is a merge nobody reviewed. It must satisfy the same rules as an original: at least
   one `Scenario:`, exactly one `check:`.
2. **REMOVED needs a reason and retires its check.** A check that still passes for deleted
   behaviour is a lie that will keep passing forever.
3. **ADDED invalidates nothing.** No existing step named the new requirement.
4. **RENAMED changes the title only.** If the body changed too, that is MODIFIED.
5. **The delta is not the spec.** It is a record of change. Merge it into `spec.md` (see below) so
   the next reader reads one document, not a delta chain. This is the mistake that has left the
   leading tool's own tracker arguing over source-of-truth after 132 comments.

## Invalidation — computed, not guessed

Do not ask an agent which tasks a change invalidates. Walk the edges the chain already declares:

```
changed FR  →  every S with satisfies: FR  →  every T with step: S
```

That is a two-level lookup over `satisfies:` and `step:`, both of which `chain.py` already
validates. Any step that claims a changed requirement is suspect; any task touching that step
follows.

**Be deliberately coarse.** A MODIFIED requirement invalidates *all* steps satisfying it and all
their tasks, even if only part of the behaviour moved. Over-invalidation costs a re-run.
Under-invalidation ships the old behaviour silently — and is unrecoverable, because nothing flags
it afterwards. Prefer the cost you can see.

This is why the rule is not "find the affected lines": build systems that tried fine-grained
inference found the coarse declared edges were safer. Declare the dependency; do not infer it.

## Procedure

1. **Stop work on every invalidated task.** Mark them `stale` in the tracker — not `done`, not
   deleted. Their commits are evidence of work done against an older intent.
2. **Write the delta** under `specs/<feature>/changes/<date>-<slug>.md`.
3. **Merge it into `spec.md`** and delete the delta's unique content from the working set; keep the
   delta file as history.
4. **Re-run** `chain.py spec` — the amended requirement must be as well-formed as an original.
5. **Re-plan only the invalidated steps.** Steps satisfying untouched requirements keep their
   review and their tests.
6. **Re-task** from the changed steps.
7. **Re-lock** only after a human has accepted the new requirement. Re-locking over a change
   without review is how the audit trail disappears.
8. **Update the PRD if the change is a scope change**, not a refinement. A requirement that adds
   capability the PRD's non-goals exclude is scope escape wearing a delta's clothes.

## What the standards require, and what this simplifies

29148's change management wants more than a delta: a Request for Change, impact assessment, review
and approval, tracked against a documented baseline with distinct approval authority per baseline.
For a 1–10 engineer team that is ceremony without a reader. Keep the two things that carry weight:

- **a baseline** — `spec.lock` is it, and it is version-controlled;
- **an impact assessment** — the invalidation list is it, and it is computed.

Get the rest when a regulator asks. Note in the delta if approval was oral.

## Three staleness classes

| Class | Detection | Who |
|---|---|---|
| Delta written but never merged into the corpus | `trace` fails on a removed requirement; a diff review sees an orphaned delta file | machine |
| Plan/task stale against a changed requirement | `trace` fails when text differs from `spec.lock` | machine |
| Implementation diverged from spec | needs reading the code | agent |

The third is the one no tool catches, and the one that produces "the spec says X, the code does Y,
both pass review". It is a review question, not a lint rule:

> For each requirement whose text changed, does the merged code still implement the *new* text, or
> the old text with a renamed test?

## Anti-patterns

| Anti-pattern | Why it fails |
|---|---|
| Editing `spec.md` in place without a delta | The change is invisible; the plan looks current and is not |
| Editing the requirement, then re-locking immediately | You have erased the evidence that anything changed |
| Asking an agent "which tasks does this affect?" | Answers vary; the edges are declared, so walk them |
| Partial invalidation to save re-runs | The unrecoverable direction is under-invalidation |
| Writing a new sibling spec | Two specs, no source of truth — the failure the leading tool has not resolved |
| Deleting stale tasks | Loses the record of what was built against the old intent |
| Renaming a requirement with a changed body | Name-keyed consumers silently lose the old content |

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

To a human, when a change is approved:

1. what changed — the delta file;
2. what it invalidates — the FR → S → T list;
3. what it costs — steps to re-run, review hours;
4. what it does *not* touch — so approval is scoped.

If (2) is empty, you have made a change nobody depended on, or you have missed an edge. Check which.