# PRD: facts as ledger items

## Problem and who has it

The owner of a study and its reviewers read evidence in itsaplan. The agents that write the study post the facts. A fact says something about a node in the project: a decision, a rule, an earlier issue. Today a fact is a comment on the study's ledger, and a comment cannot be linked to anything. A reader who meets a fact cannot follow it to the issue it is about. They read the text, find an identifier and search for it. The issue never shows that a fact cites it, so the evidence is invisible from the place where the decision is made.

## Success measures

1. **Cited issues are linked.** Goal: a reader follows each fact to the issues it cites. Signal: cited issues that the fact's item links to. Metric: linked cited issues divided by cited issues, per study. Baseline: 0 of 28 facts link to anything (the APIPE-358 ledger, read 2026-12-18). Bands: passable at 90%, good at 100%. Observation: the study validator's count on each study, from the first study that uses the new form. Checkable at MVP on that study.
2. **Counter-measure: no duplicates, floor 0.** Goal: a rerun changes nothing. Signal: fact IDs that occur twice on one ledger. Metric: count per study, after any number of reruns. Floor: 0. Observation: after each rerun.
3. **Counter-measure: existing studies unchanged, floor 0 new defects.** Goal: studies written before the change still validate. Signal: validator defects on existing studies. Metric: count, before and after the change. Floor: 0 new. Observation: at release.

## Scope and non-goals

**In this version:**
- A writer that posts each fact as a child item of its study's ledger, and links it to each issue it cites.
- A rerun that creates nothing already present.
- The study validator accepts fact items beside comments.

**Later:**
- *Migrating existing comments into items.* Excluded: converting facts already posted. Reason: posted history stays as it was. Would return if: a reader needs one study's facts as items.
- *Superseding a fact item.* Excluded: correcting an item fact in place. Reason: supersession exists for comments only. Would return if: a study has to correct an item fact.
- *Hiding sub-items from the project list.* Excluded: changing what the list shows. Reason: the API offers no way to exclude them. Would return if: the spike finds the list unacceptable.

**Never:**
- *Changing how itsaplan draws links.* Excluded: it belongs to the platform. Would return if: the platform changes.

## Open decisions

| # | Decision | Owner | Date | Disposition | Options | Recommended, and why |
|---|---|---|---|---|---|---|
| 1 | Does the project list show sub-items acceptably? | the study owner | 2026-12-19 | human | (a) run the spike before shipping the writer; (b) ship, then check | (a). The list is mostly sub-items already, so a bad list would show only after many studies. |
| 2 | How does the writer create items? | the study owner | 2026-12-19 | human | (a) a new store operation through the store daemon; (b) the writer calls the tracker with the key; (c) items made by hand | (a). The daemon keeps the tracker key, which is already its job. (b) hands the key to another program. (c) makes the feature manual. |
| 3 | Which column does a fact item sit in? | the study owner | 2026-12-19 | human | (a) Done; (b) Backlog | (a). A fact is established, not pending. Backlog would make facts read as tasks. |
| 4 | A fact cites a node that is not an issue. | the study owner | 2026-12-19 | human | (a) keep it as text and say so in the fact; (b) refuse the fact; (c) link through a document | (a). Links join issues only, so refusing would block real findings. |

Decisions 1 and 2 block the writer. Decisions 3 and 4 do not block the first slice.

## Tier

**Tier 3.** The writer creates one item per fact, so a study writes to the tracker in bulk. The store daemon gains an operation whose callers are the study store, the inbox and the study validator.
Paths touched: the evidence-study skill's scripts and docs; the store daemon and its tool table; the itsaplan adapter; the store contract references; the study tests.

## Constraints

- The tracker key is read only by the store daemon.
- A fact is written once. A rerun never writes it again.
- A study written before the change validates unchanged.

## Invariants

- A fact has one ID on its study's ledger, whether it is a comment or an item.
- The key that cites a fact is the key of the item that holds it.
- A fact item's parent is its study's ledger, and nothing else.

## First slice

One fact item, created under the study's ledger and linked to one cited issue, through the new store operation. Then a rerun that creates nothing. This proves the link path and idempotency together, on the smallest case that matters.

## Handoff

- Constraints (not goals): the tracker key is read only by the store daemon; a study written before the change validates unchanged; a rerun creates nothing.
- Blocking decisions: 1 and 2, decided by the study owner.
