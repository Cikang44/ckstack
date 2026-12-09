---
name: review-code
description: Review a diff against its stated requirement, ordered by what review actually catches and what it misses, with a precision strategy that keeps the findings acted on. Use when reviewing a change, or when an automated reviewer's findings are being ignored.
---

# Reviewing code

Review the diff. Not the author's reasoning, not the whole file, not the style — the diff, against
a named requirement, in the order the miss data justifies.

## What review is actually for

Two numbers set the frame, and both are uncomfortable.

**Reviewers comment about far more than defects.** In Microsoft's CodeFlow: ~15% of comments
indicate a possible defect, and at least 50% concern readability or style. Across four independent
settings, the changes review produces split roughly **75:25 maintainability to functional**.

**Reviewers find a small share of what is wrong.** On 16,779 merged Apache-domain PRs, 187
confirmed missed bugs = ~1.1% of PRs carried a defect review let through — but the misses were
concentrated: **51% were semantic or logic errors**. You are most likely to miss the thing that
matters most.

So a reviewer should not imitate human comment distribution. Humans over-index on readability
(46% of comments) and under-produce the classes that actually get acted on.

## Order of review

Order by measured miss rate and measured value, not by what is easy to see.

| # | Look for | Why this position |
|---|---|---|
| 1 | **Intent fit** — does the diff do the requirement, and only the requirement? | Wrong-but-clean is the expensive failure; scope escapes pass every test |
| 2 | **Semantic and logic errors, including exception paths** | 51% of missed defects; the class humans are worst at |
| 3 | **Interface and resource lifetime** — contracts against callers, open/close pairing | Catchable by reading the diff, silently wrong at runtime |
| 4 | **Validation and trust boundaries** — is untrusted input checked at the edge? | The security class review catches well; SAST does not replace it |
| 5 | **Concurrency** — shared state, ordering, reentrancy | Rare, unbounded cost when wrong |
| 6 | **Structure** — does this belong here, is it duplicated? | Maintainability is 75% of review's value; do it, but do not start here |
| 7 | **Naming, comments, formatting** — **capped** | Lowest value per finding, and a linter's job |

Read the requirement first. Then the diff. Then the surrounding call sites — but only the ones the
diff touches.

## What a machine should own, and must not be raised by you

If a tool can decide it, the tool should decide it, and a reviewer repeating it is noise that trains
people to ignore findings.

| Machine owns | Evidence |
|---|---|
| compile, typecheck, lint, format | decidable |
| naming conventions, import order | decidable |
| SAST: dangerous functions, injection sinks, hardcoded secrets | **CWE-676: zero escapes under review** — fully decidable, so review adds nothing |
| licence, dependency, SBOM checks | decidable |
| missing null checks where nullability is expressible | decidable |
| test existence | decidable |
| diff scope (touched only declared files) | decidable |

| Reviewer owns | Evidence |
|---|---|
| intent mismatch | not decidable; the top failure |
| authorisation and access control | requires intent, not pattern |
| trust-boundary input validation | context-dependent |
| resource lifetime | requires cross-file reasoning |
| interface contracts against real callers | requires call-site knowledge |

Security review is **CWE-dependent** and the split is sharp: dangerous-function and resource-leak
classes are near-fully caught by review, while some logic classes (`CWE-682` arithmetic, ~80%
caught) are partly caught, and others escape review almost entirely. Do not claim review is a
security control in general; claim it for the classes it covers and let SAST take the rest. Google's
Tricorder runs exactly this way: an analyzer is admitted only under 10% effective false positives,
and the platform-wide rate is under 5%.

## Precision is the whole game

An ignored reviewer is worse than no reviewer. Every number below is a reason to filter hard.

| Measure | Number | Source kind |
|---|---|---|
| Atlassian's reviewer, 12 months, ~2,000 repos | **38.7% code-resolution**; by class: readability 43.3%, functional 41.9%, bug 36.2%, style 28.6% | production |
| ByteDance BitsAI-CR | 75.0% precision, but **26.7% of comments became outdated** as the code moved | production |
| Human review comment resolution (reference point) | ~44% of commented lines | production |
| Google's suggested-edit reviewer | calibrated to **50% precision** on purpose | production |

**Aim at human parity (~44% resolution), not at 90% precision.** Chasing precision past that
suppresses real findings faster than it removes noise.

Four mechanisms make that achievable:

1. **Two-stage generation then filter.** Generate candidates, then decide "would the author change
   this line?" — the stage that lifts resolution.
2. **Per-class thresholds, never one global threshold.** Confidence is not calibrated across defect
   classes; a single threshold was measured to be ineffective.
3. **Cap findings by diff size.** Usefulness falls past ~400 changed lines, and reviewers report
   that unfamiliar or large files take longer and get reviewed worse. Ten findings on a 50-line
   diff is a review; ten on a 2,000-line diff is a scattergun.
4. **Never comment on unmodified lines**, and never re-raise a finding already addressed. Findings
   on untouched lines are the single most-cited practitioner complaint about automated review.

Adopt the metric that matches the goal: **effective false positive = the developer took no positive
action**. Not "was the finding technically wrong" — "did it cause work".

## The output contract

One record per finding:

```json
{
  "file": "src/theme/resolve.ts",
  "lines": "42-58",
  "class": "semantic | security | interface | resource | concurrency | structure | docs",
  "severity": "blocked | deferred | nit",
  "criterion": "FR-002",
  "statement": "the defect, one sentence",
  "evidence": "the concrete input or call path that fails"
}
```

Rules:

- **`evidence` is mandatory and concrete.** A finding you cannot demonstrate with an input is an
  impression. This single field does more for precision than any prompt tweak.
- **`criterion` or `none`.** A finding with no requirement behind it is either scope the reviewer
  invented or a real gap in the spec — say which.
- **Three severities only.** `blocked` means it must be fixed to merge; `deferred` becomes a
  backlog item; `nit` is recorded and not raised. Collapsing out-of-scope findings into `deferred`
  is the anti-loop guard.
- **No praise, no questions.** Those are ~19.5% of human review comments and they are conversation,
  not review.
- **Detection, not rewriting.** Name the defect and the smallest fix. A reviewer that produces a
  replacement cannot itself be reviewed.

## Agent-written code

Measured difference: agent-authored PRs carry **~1.7× more findings per PR** and fewer still merge
— 71.5% of 33,596 agent PRs merged, and the largest single reason a rejected one never merged was
review. So agent PRs need *more* review capacity, not less, and they arrive in the volume that
already bottlenecks human reviewers.

Two consequences for this skill:

- **Cap the diff, not the findings.** If the change is large, the answer is "split it", not "review
  harder" — review quality degrades with size regardless of who wrote it.
- **Check the tests before the code.** An agent that weakened a test to pass it has produced a
  green build and no evidence. LLM-written tests carry a happy-path bias with weak oracles, so a
  passing suite is not proof the change is right.

## Context

Give the reviewer: the diff, the requirement, the acceptance checks and their results, the touched
call sites, and the project's vocabulary.

Withhold: the author's rationale and the generating conversation.

Note the evidence honestly — a 108-participant RCT found **no anchoring effect** in peer review,
while adding project context to a review model *improved* precision (0.57 → 0.75) and cut false
positives by 42%. Withholding context does not buy independence; withhold the argument, keep the
context. Self-preference, not anchoring, is the reason to use a different model — and note that a
same-vendor model is not a different reviewer.

Giving the model the diff alongside the comment barely changes review-comment *classification*
quality (F1 46.2 → 46.9 for a 405B model), which is a useful caution: the diff is necessary context
but not sufficient. The model still has to reason.

## Anti-patterns

| Anti-pattern | Why it fails |
|---|---|
| Reviewing style and naming | A linter's job; trains people to skim |
| One global confidence threshold | Not calibrated across classes; measured ineffective |
| Commenting on unmodified lines | Top practitioner complaint; kills adoption |
| Re-raising an addressed finding | Reads as not having read the response |
| "Consider extracting a helper" with no evidence | Not a defect; produces churn |
| Reviewing a 2,000-line diff in one pass | Quality collapses past ~400 lines |
| Claiming review is a security control | CWE-dependent; some classes escape near-entirely |
| Chasing 90% precision | Suppresses real findings; aim at human parity |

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

## Definition of done

Every finding: classified, evidenced, severity-assigned, and traceable to a criterion or explicitly
`none`. No finding on an unmodified line. No praise. The reviewer never merges — the human does, and
reads the criterion and the check result rather than the summary.