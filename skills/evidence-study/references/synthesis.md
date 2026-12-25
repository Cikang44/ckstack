# Writing the report and closing the run

Read this at Phase 4, and again before the last comment.

## Report structure

Structure that survived contact with a real decision-maker:

1. **Executive summary** — recommendation, top risks, next actions. Under 300 words.
   **Every material claim here cites its fact ID.** The summary is the artefact most readers
   will read and the least likely to be audited, which is exactly why it carries IDs.
2. **Landscape / comparison** — the matrix, then *table stakes vs. differentiators*.
3. **Options** — a weighted matrix where **you state and justify the weights**. The weights are
   the argument; a matrix without them is arithmetic pretending to be judgement. Note that
   adding an option can reorder the top two purely from normalisation.
4. **Reference design** — components, the lifecycle as numbered steps, MVP vs. scale.
5. **Threat/risk model** — threat, impact, mitigation, control, residual risk.
6. **Cost model** — assumption table first, then scenarios, then sensitivity. Every number traces
   to a fact or is labelled an assumption.
7. **Build vs. adopt** — with license and maintenance health, dated.
8. **Open questions and first spikes** — each open question gives at least two options, a recommended option and the reason for it, and each spike has hypothesis, test, pass/fail metric, effort.
9. **Scope and roadmap.**
10. **Sources, limitations, confidence** — per-fact source list, and an honest statement of what
    you could not verify.

**State the trade-off on every recommendation.** A recommendation without its cost is advocacy.

## Closing the run

A study that ends with a recommendation and nothing else is **easy to forget and impossible to
resume**. Do this before the last comment.

1. **Retire the transient objects.** Tasks and workstream items go to `done`; decisions get a
   one-line outcome comment saying what was decided, and a register row in the map with status
   `proposed`, `accepted`, `superseded` or `open` (with a date). A board whose study
   items all sit in `in progress` teaches readers to ignore the board.
2. **Move every deferred recommendation to a `[DEFERRED]` node with a definition of done.**
   A recommendation left inside the report body is a recommendation nobody will execute. It needs
   its own item, and the item needs a "done" test — otherwise it re-enters the stack as folklore.
   A `[DEFERRED]` item with no merge behind it (a doc, tracker or config fix) is closed only by a
   comment that states its done test and the measured result. Setting the status without that
   comment is the failure this rule exists to catch: a batch of items set Done with no check, one
   whose test was never run.
3. **State the stop reason and the resumption point.** Stop reason is machine-readable
   (`complete`, `budget_ceiling_reached`, `synthesis_reserve_reached`, `wall_time_reached`,
   `search_limit_reached`). The resumption point is prose: given the ledger as it stands, the
   next run's first task.
4. **List what a later reader would have to trust you on.** Facts graded `inference`,
   `unjudgeable` or `absent` are the study's soft spots. Name them in the report's limitations and
   do not let a later skill re-assert them as established.

Then hand off. If the work continues, it is one of two skills, and they share this store:

| The next question is… | Use |
|---|---|
| "what do these results add up to?" — several finished studies, no new retrieval | `study-synthesis` |
| "is this study right?" — extend or attack it | `study-review` |

Neither starts from zero. Both read the ledger of the study they continue, which is the only
reason the ledger exists.
