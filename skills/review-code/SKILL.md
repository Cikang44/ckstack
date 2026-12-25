---
name: review-code
description: Review a code change (a diff, branch or pull request) against the requirement or ticket it is meant to satisfy, ordered by what review actually catches and what it misses, with a precision strategy that keeps the findings acted on. Use for any request to review, check or assess a change, including whether a diff implements a requirement or meets acceptance criteria, and when an automated reviewer's findings are being ignored. Not for specs, plans or studies.
---

# Reviewing code

Review the diff. Not the author's reasoning, not the whole file, not the style — the diff, against
a named requirement, in the order the miss data justifies.

## What review is actually for

A key such as `[R1]` names a source in [`references/evidence.md`](references/evidence.md).

**Reviewers comment about far more than defects.** At Microsoft about 15% of comments indicated a possible defect,
and at least half concerned long-term maintainability [R1]. In a study of industrial and student reviews, about 75%
of findings did not affect visible behaviour [R2].

**Review lets defects through.** On 16,779 merged Apache pull requests, 187 missed bugs were later found in 173 of
them, and 51.34% of those bugs were semantic [R3]. You are most likely to miss the thing that matters most.

So a reviewer should not imitate the human mix of comments. Readability was 46.0% of human comments on one company's
projects and 24.5% on open-source ones [R4].

## Order of review

Order by measured miss rate and measured value, not by what is easy to see.

| # | Look for | Why this position |
|---|---|---|
| 1 | **Intent fit** — does the diff do the requirement, and only the requirement? | Wrong-but-clean is the expensive failure; scope escapes pass every test |
| 2 | **Semantic and logic errors, including exception paths** | The largest class of missed bugs [R3] |
| 3 | **Interface and resource lifetime** — contracts against callers, open/close pairing | Catchable by reading the diff, silently wrong at runtime |
| 4 | **Validation and trust boundaries** — is untrusted input checked at the edge? | The security class review catches well; SAST does not replace it |
| 5 | **Concurrency** — shared state, ordering, reentrancy | Rare, unbounded cost when wrong |
| 6 | **Structure** — does this belong here, is it duplicated? | Most of what review finds [R2]; do it, but do not start here |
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
| SAST: dangerous functions, injection sinks, hardcoded secrets | Dangerous functions never escaped review in one project [R5]; a tool decides it anyway |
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

Security review is **CWE-dependent**: dangerous-function and resource-release weaknesses were nearly all caught,
incorrect calculation about 80% of the time, and some classes almost never [R5]. Do not claim review is a security
control in general. Google admits an analyzer at under 10% effective false positives, and its platform-wide rate is
under 5% [R6].

## Precision is the whole game

An ignored reviewer is worse than no reviewer. Every number below is a reason to filter hard.

| Measure | Number | Source kind |
|---|---|---|
| Atlassian's reviewer, 12 months, over 2,000 repositories | 38.7% of comments led to a code change [R7] | production |
| Human comments, same deployment | 44.45% [R7] | production |
| By class of generated comment | readability 43.3%, bug 41.9%, maintainability 36.2%, design 28.6% [R8] | production |
| ByteDance BitsAI-CR | 75.0% precision; flagged lines later changed peaked at 26.7%, against 35% to 46% for human comments [R9] | production |
| Google's suggested edits | tuned to a 50% precision target on purpose [R10] | production |

**Aim at human parity on comments acted on, not at 90% precision.** Chasing precision past that suppresses real
findings.

Four mechanisms help:

1. **Two-stage generation then filter.** Generate candidates, then decide "would the author change this line?"
2. **Thresholds per group, not one global threshold.** Google found one threshold across programming languages did
   worse [R11]; expect the same across defect classes.
3. **Cap findings by diff size.** Keep a review under about 400 changed lines [R12]; usefulness also falls as the
   number of files grows [R1].
4. **Never comment on unmodified lines**, and never re-raise a finding already addressed.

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
- **No praise, no questions.** Together they were 19.5% of one set of human comments [R13], and they are
  conversation, not review.
- **Detection, not rewriting.** Name the defect and the smallest fix. A reviewer that produces a
  replacement cannot itself be reviewed.

## Agent-written code

Agent-authored pull requests carried about 1.7× more findings in one vendor's analysis [R14]. Of 33,596 agent pull
requests, 71.48% merged, and the largest group among the rejected ones closed with no meaningful human review [R15].
So agent work needs review capacity, and it arrives in the volume that already bottlenecks reviewers.

Two consequences for this skill:

- **Cap the diff, not the findings.** If the change is large, the answer is "split it", not "review
  harder", whoever wrote it.
- **Check the tests before the code.** An agent that weakened a test to pass it has produced a
  green build and no evidence. Generated tests leave most null, empty and negative cases
  uncovered [R16], so a passing suite is not proof the change is right.

## Slop: name the definition, and do not review for it

Review does not find slop. Review catches intent fit; slop is a measured property of the trajectory and the suite,
and `ck-ship` owns that measurement (step 4 monitors it while the change grows; step 5 gates on mutation). This
skill's definition is the one in `ck-ship`: unnecessary code volume, control-flow complexity, or maintainability debt
beyond what the task requires. When a finding says "slop", say what was measured.

Do not raise duplicated lines as slop. Human code had more duplicated lines than agent code, 27.57% against 14.29%
[R19].

## Context

Give the reviewer: the diff, the requirement, the acceptance checks and their results, the touched
call sites, and the project's vocabulary.

Withhold: the author's rationale and the generating conversation.

An existing comment primed reviewers only towards a kind of bug they did not normally look for [R17], so showing
other findings is not a large risk. Self-preference is the reason to use a different model: a model scores its own
output higher [R18].

## Anti-patterns

| Anti-pattern | Why it fails |
|---|---|
| Reviewing style and naming | A linter's job; trains people to skim |
| One global confidence threshold | Did worse than a threshold per group |
| Commenting on unmodified lines | The author did not change them; kills adoption |
| Re-raising an addressed finding | Reads as not having read the response |
| "Consider extracting a helper" with no evidence | Not a defect; produces churn |
| Reviewing a very large diff in one pass | Split it; see the size bound above |
| Claiming review is a security control | CWE-dependent; some classes escape near-entirely |
| Chasing near-perfect precision | Suppresses real findings; aim at human parity |

## Run rules: how this stage runs

The run rules — trigger, states, labels, the command table, the comment convention and
who may write — are identical at every stage and are defined once, in [factory-router](../factory-router/SKILL.md#run-rules). Read them there; do not restate them.

Stage-specific, and only what differs at this stage: `review` is written on the first round that
sends findings back, never on an instant accept.

## Definition of done

Every finding: classified, evidenced, severity-assigned, and traceable to a criterion or explicitly
`none`. No finding on an unmodified line. No praise. The reviewer never merges — the human does, and
reads the criterion and the check result rather than the summary. Findings are advisory: none of
them blocks a merge, and only a required check can (`ck-ship`, step 6).