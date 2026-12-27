---
name: factory-router
description: Choose the next factory skill for a tier-3 feature from its artefacts, and ask a human about any study request. Deterministic; invokes nothing itself. Use when a tier-3 item's next step is unclear, or before starting a tier-3 step by hand. A tier of 1 or 2 goes to ck-ship, after the study and lock checks.
---

# Factory router

`<skills>` is the folder that holds the skills: the parent of this skill's base directory (`skills/` inside ckstack). Run commands from the project's root.

The entry point to the router. The logic lives in `<skills>/prd-pipeline/scripts/route.py` (FR-101).
This skill wires it into the factory (FR-102). It decides; you act.

## What to run

From the repo root:

    python3 <skills>/prd-pipeline/scripts/route.py --tier 3 specs/<feature>

When installed, the same script is at `~/.claude/skills/prd-pipeline/scripts/route.py`. The
tier is the one written on the item. A tier of 1 or 2 goes to `ck-ship`, after the same study and lock checks; an undeclared tier is an ask.

The output is one JSON object: `action`, `skill`, `reason`, `question`, `options`.

## What to do with each action

| action | meaning | what you do |
|---|---|---|
| `invoke` | the next step's skill is `skill` | load that skill and follow it. The router names the step's skill, never this one |
| `ask` | a human decides | post `question` and `options` on the item, with the recommended option and its reason, then apply the open-question rule below |
| `stop` | the state cannot be trusted | report `reason`, repair the named artefact, then route again |

## Rules the router keeps, and you must keep too

These are the router's current behaviour. The precedence rule below is not yet confirmed by its owner.

- **Never invoke a study skill** (`evidence-study`, `study-review`, `study-synthesis`) because a
  route said so. A study request is an `ask`. A human commissions it, because it spends money and time.
- **Any spec line that mentions a study asks,** at every tier. A human reviews the line and either
  rewrites it or marks it `study-ack:` in the spec. The marker is recorded in the spec, so the
  clearance survives across runs.
- **A locked requirement that changed or was removed** goes to `spec-evolution` before any skill,
  at every tier.
- **An untrusted lock stops everything.** A dangling, unreadable, or malformed lock, or a lock with
  no spec, is a `stop`, not a guess.
- **Precedence when a study ask and drift both apply:** the study ask comes first, because an ask
  invokes nothing and the drift remains after the answer. Current behaviour, unconfirmed by the owner.

## Open questions: options and recommendation

Every `ask` carries at least two options and one recommended option with a reason. The router's `options` field holds the options; the recommendation and its reason are posted with the question, because the router's output has no field for them.

In an orchestrated or unattended run, an `ask` that is not human-only proceeds on its recommendation, and the item records it as "proceeding on recommendation". Human-only asks stop in any mode and never proceed on a recommendation. The human-only asks are a tier confirmation, a study commission (every study ask), and any change to a skill or its gates.

## Run rules

The run rules are identical at every factory stage. The stage skills (ck-ship, prd-pipeline, prd-authoring, prd-to-spec,
spec-to-plan, plan-to-tasks, review-spec-plan, spec-evolution, review-code, tasks-to-mvp) cite this section and do not
restate it.

- **Trigger.** A run starts only from an explicit trigger on the item. The run's own writes never start one.
- **One run per item.** At most one live run per item and mode. A second request on a live item is a steer to that run,
  and the reply says so.
- **Answers are on the item.** A research finding or an answer is a comment on the item. An answer that stays in the
  requester's context is invisible to the board and to the next agent.
- **Only the store writes external state.** A role returns a report and stops. Every external write is idempotent on a
  stable id, so a repeated write is one record.
- **Comment convention.** Each role turn posts one comment headed `[role:<role>][run:<run>][seq:<n>]`, so a flat stream
  can be ordered and deduplicated.
- **Cancel, never delete.** Stop a run by cancelling it. Never stop one by deleting the item.
- **Artefacts live in the repository.** Specs, plans and deltas are files, referenced from the item by path. The item body
  belongs to the person who wrote the requirement.
- **Acceptance is not completion.** An accept parks the run in review. An item reaches Done only when a merge is observed,
  or a done test and its result are recorded.
- **Unapplied labels are logged, not fatal.** Check the log before assuming a label applied.

These rules are prose. The boundary check `check-boundary.ts --skill ck-ship|tasks-to-mvp|skill-evolution` checks that each
finished step left its store record. It does not check how a run behaved.

### Commands

| Command | Meaning | Writes to the tracker |
|---|---|---|
| `ask` | one answer on the item; no code change | a reply comment |
| `research` | plan and fan out researchers; post the finding | a finding comment; no diff |
| `run` | change code for the item, in its own worktree on its own branch | comments and state |
| `steer` | add guidance to a live run | a "steering queued" comment |
| `cancel` | stop a live run | a state comment |

The `run` command is carried out by deliver-subagent or deliver-roles, which have the runner for code changes. The other commands have no runner in this repo.

Choose by cost. `ask` and `research` produce no diff and are cheap. `run` is the only command that writes code. Use
`research` for "investigate", "compare" or "how does X work", and never answer those from your own context. The topic must
be a question, not a task: "Where is retry backoff configured?" works, and "Make retries work" is a `run`.

## Oracle

`scripts/test-wiring.sh` (FR-102) runs the command written above on a fixture and checks the
pipeline skill's cross-reference. `prd-pipeline/scripts/test-route.sh` (FR-101) covers the logic.

## Store

The router reads the item's artefacts and writes nothing to the store. Any state or label it names follows the vocabulary in [store-contract section 6](../store-contract/references/store-contract.md#6-statuses-and-the-label-vocabulary). The shared rule is [../store-contract/references/store-rules.md](../store-contract/references/store-rules.md).
