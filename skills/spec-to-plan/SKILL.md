---
name: spec-to-plan
description: Turn numbered requirements into an ordered design plan where every step declares what it satisfies and which files it touches. Use after the spec is approved, before decomposing into tasks.
---

# spec → plan

Decide *how*, in units a reviewer can bound, without touching the requirements.

**Tier 3 only** (see `prd-pipeline`, Tiers). A tier 2 change names its files and its `check:` in
its one-paragraph spec; it has no plan.

**Ends with:** `plan.md` that passes `chain.py plan`, meaning every step satisfies a real
requirement and every requirement has at least one step.

## What this artefact is for

Two jobs, and only two:

1. **Answer the requirements.** A step exists because some `FR-NNN` needs it. A step that
   satisfies nothing is scope the human never approved.
2. **Bound the blast radius.** `files:` is what review scopes to and what diff-scope CI enforces.
   A step with no declared file set cannot be checked for "did it touch only what it said".

The plan is **volatile on purpose**. It is where implementation detail lives, so that detail can
be rewritten when you learn something, without editing the requirements record.

## Rules

1. **Every step gets `satisfies:`** naming real `FR-NNN` ids. `chain.py plan` fails on an unknown
   id and on a requirement no step covers.
2. **Every step gets `files:`** — the actual paths, comma separated. Be honest; listing
   `src/` when you mean three files defeats the purpose.
3. **Every step gets a `check:`.** This is what stops the execution loop when the step fails.
   `human-verified` is acceptable but counts against you — a plan made mostly of human gates has
   moved the work, not done it.
4. **Order by dependency, not by comfort.** A step may assume earlier steps are committed. If it
   cannot, say so explicitly rather than relying on a reader to infer it.
5. **Size to a reviewable diff: under ~400 changed lines.** Human review discovers roughly 70–90%
   of defects at 200–400 LOC over 60–90 minutes, and accuracy drops sharply beyond that. A step
   that will produce a 2,000-line diff is not a step, it is a project.
6. **Mockup review first, for UI features.** If spec.md has any `screen:` attribute, do not plan
   until `mockup-check` passes on `specs/<feature>/` (prd-to-mockup skill), with every screen
   reviewed. A feature with no `screen:` attributes is not affected. This is the pre-plan review
   gate accepted in D5 (APIPE-398).

## Step granularity

One step = one coherent change to one layer. Symptoms you have the granularity wrong:

| Symptom | Fix |
|---|---|
| A step lists five unrelated files | It is several steps |
| A step's `check:` is "tests pass" | Too coarse — name the test that would fail |
| Two steps always land in the same commit | They are one step |
| A step cannot be reviewed without the next | Split differently or merge |
| A step's `files:` is `src/**` | You have not designed this yet |

## Ordering that avoids rework

Put **data shape and interfaces first**, then behaviour, then presentation. Reasons:

- A shape change after behaviour is written forces a rewrite of every caller.
- Interfaces can be exercised by a test before either side exists.
- Presentation changes are cheap to move; schema changes are not.

If two steps could go in either order and neither unblocks the other, they are probably one step
with a confusing split.

## Where the design lives

Write down, in `plan.md` prose above the step list:

- the shape of the data (tables, types) at the level the next reader needs;
- the interfaces between new and existing code;
- what you are deliberately **not** doing, and why;
- the rollback: how to undo this if it ships broken.

Keep it to what the executor needs, at most about a page. A plan that restates the requirements is
two artefacts doing one job, and they will disagree eventually. The steps are the batch bound, not
the prose: each `S-NNN` is one reviewable change under ~400 lines, so a long design section cannot
be used to justify a large step.

## The traceability you must not skip

`chain.py plan` checks backward coverage: every requirement has a step. It cannot check whether
the step *actually* satisfies it — that is a judgement. Apply it:

> For each `satisfies:` entry, state the observable outcome of that step and confirm it is the
> outcome the requirement demands. If you cannot state it, the step is not designed yet.

Requirements with `check: human-verified` will have steps whose checks are also human. That is
consistent, and it is the set a human must personally sign off in the merge.

## Conductor: how this stage runs

The conductor's behaviour — trigger, states, labels, the command table, the comment convention and
who may write — is identical at every stage and is defined once, in the `conductor` skill. Read it there; do not restate it.

Stage-specific, and only what differs at this stage: nothing. The plan is an artefact in the
repository, referenced from the item by path.

## Self-check

```bash
# chain.py ships inside the prd-pipeline skill. Resolve it: first the sibling of this skill, with
# SKILL_BASE set to the "Base directory for this skill" the host printed when it loaded this skill;
# then the usual install roots. Set CKSTACK_SKILLS to the skills/ dir of a checkout elsewhere.
C="${CKSTACK_SKILLS:-}/prd-pipeline/scripts/chain.py"
[ -f "$C" ] || C="${SKILL_BASE:-}/../prd-pipeline/scripts/chain.py"
[ -f "$C" ] || C=$(ls ~/.agents/skills/prd-pipeline/scripts/chain.py \
                     ~/.claude/skills/prd-pipeline/scripts/chain.py 2>/dev/null | head -1)
[ -f "$C" ] || { echo "prd-pipeline skill not installed; set CKSTACK_SKILLS or SKILL_BASE" >&2; exit 2; }
$C plan  specs/<feature>
$C trace specs/<feature>    # requirement → step → task → check; tasks may be missing yet
```

## Anti-patterns

| Anti-pattern | Why it fails |
|---|---|
| A step "refactor for clarity" with no requirement | Unapproved scope, unreviewable diff |
| Design detail backfilled into `spec.md` | Makes the stable artefact volatile |
| Every step `human-verified` | The plan has moved the work rather than doing it |
| Steps ordered by file, not by dependency | Every step blocked by the last one but pretending not to be |
| Declaring `files:` as a directory | Diff-scope cannot enforce a prefix meaning |

## Output contract

```
specs/<feature>/plan.md
  (prose: data shape, interfaces, non-goals, rollback)

  - **S-001** Add the theme column and accessor.
    - satisfies: FR-001
    - files: src/db/schema.ts, src/theme/repo.ts
    - check: `npm test -- theme.repo`
```

Next stage: `plan-to-tasks`.