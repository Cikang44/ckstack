# It's a Plan object model for `evidence-study` runs

**Purpose.** One page that answers: for each kind of data the skill produces, *what object*
does an agent create or update in It's a Plan (or Linear, Jira, GitHub Issues), and how.

**Status.** Normative for `evidence-study` v2. Verified against the live itsaplan instance
(origin in `ITSAPLAN_BASE`) (2026-12-10). Everything below was exercised through its MCP
toolset or its REST API, not inferred from the UI. The project-list facts (§2c) and the
item read-back and link facts (§2d) were verified live on 2026-12-18. The fact-item behaviour
(§3, §4, §6) is read from `fact-items.js` and `validate-run.js`, and passes
`test-fact-items-writer.sh` and `test-fact-items.sh`. Those run against a stub store and a files
store, not the live instance. What is not built for items is marked **not built** and listed in §10.

**Role.** This is the *itsaplan adapter* of the store contract. The concepts (node, note, fact,
document, register) are defined without any product in [`store-contract.md`](../../store-contract/references/store-contract.md);
this page maps each one to an itsaplan object. A store with other objects needs its own adapter
page, not an edit here.

---

## Contents

- The rule behind every mapping
- The mapping — which platform object each kind of data becomes
- One parent per run (normative)
- The project issue list: child filter, no exclusion, paging
- Reading items back, and linking them
- Why facts are items, and what that costs
- Naming grammar
- Labels — the vocabulary
- Lifecycle — what happens, in order
- Update discipline — comments, not edits
- Anti-patterns
- When the store is the filesystem
- Porting to other platforms
- What is verified, and what is inference

## 1. The rule behind every mapping

> **Store what you will query; describe what you will read.**

Three constraints drive all of it, and none are preferences:

| Constraint | Consequence |
|---|---|
| **An issue's body is mutable history.** Updating `description` leaves no trace of the old text. | Anything that changes during a run must be a **comment**, not an edit. Only the issue's *column* and *labels* carry mutable status. |
| **The board shows issues, not comments.** Every issue is a board card. | Anything created at volume is a row in the flat project list. A fact is a child item, so a ledger of 186 facts adds 186 rows (§3). |
| **The project list has a child filter, and nothing excludes children from it.** `parentId` returns one item's children (§2c). Without it, the list returns every issue flat, children included. | "It's a sub-issue, it won't clutter the board" is **false**. Do not rely on hierarchy for noise control; a top-level view is built by the reader. |

---

## 2. The mapping

Ten kinds of data. Each row is a decision.

| # | Data | Object | Created | Updated | Never |
|---|---|---|---|---|---|
| 1 | Charter — question, assumptions, effort/breadth/budget, accepted bias cost, **current status** | **One issue** `[CHARTER] …` | once | column + labels; status text as a **comment** | rewrite the rationale |
| 2 | Workstream grouping | **Label per workstream** `ws:1` … `ws:n` | with project setup | — | one issue per workstream |
| 3 | Task + delegation brief | **Issue** `[T1.1] …`, label `ws:1` | once | column (`Todo`→`In Progress`→`Done`), assignee | editing the brief after dispatch |
| 4 | **Fact** (claim + grade + sources + cites) | **Child item** of the `[LEDGER]` issue, titled `F12 — <claim>`, with a `relates` link to each issue its `Cites` field names | once; a rerun resumes it and creates nothing | the writer never edits it; supersession is **not built** (§7) | editing a fact item, or posting a changed claim under its ID (the writer refuses it) |
| 5 | Fact's grade | **Text**: a `Grade:` line in the item body. The grade-axis labels `prov:*`, `sup:*` are **not applied** by the writer (not built) | with the fact | — | creating one label per grade↔combo |
| 6 | Volatile / re-verify date | Legacy comment form only: a `Volatile:` line with the date in the comment body (`post-facts.js`). The `volatile` label is applied by no script. For items: **not built** (no field in the item body, no label) | with the fact (legacy) | — | a separate "expiry" issue |
| 7 | Supersession | **Not built** for items: the writer refuses a changed claim under an existing ID and writes no superseding item. `post-facts.js` writes no superseding comment or reply either | — | — | editing or deleting the old fact; re-posting it under the same ID |
| 8 | Decision `Dk` | **Issue** `[D1] …`, label `decision` | Phase 1 | column; coverage notes in **comments** | making the decision an epic |
| 9 | Findings comment from a task | **One comment on the task issue** | at task end | never | multiple comments per task |
| 10 | Final report | **Docs page**, a child of the study map; the `[REPORT] …` issue is a pointer to it | Phase 4 | version-checked page update (F13); the pointer's column | re-creating the page on edit |
| 11 | Derived counters (facts held, calls used, stop reason) | **Charter comment** | each checkpoint | append a new one | hand-typed totals in any body |
| 12 | Spike / open question | **Work item** with label `spike` / `open-question`, cited by issue key (`PROJ-995`), never `S1`: the validator reads `S\d+` as a fact ID | as discovered | state | burying it in a report appendix |
| 13 | Study map: reading order, links, decision register | **Docs page**, one per study, no facts in it | Phase 1 | register rows added as decisions change; the page itself by version-checked update | facts in the body (F6); a second map for the same study |
| 14 | Decision register row: ID, question, outcome, status, basis | **Row in the map's `## Decision register` table** | at the decision | status change by a new superseding row; a superseded row names its replacement (`replaced by D4`) | editing a row's status in place |
| 15 | Project study index: each study's root, ledger, map or report | **Docs page**, one per project | when a study is created | a new row per study | hand-typed counts, or a study found only by scanning issue titles |

**Objects you do not create:** one item per workstream, one item per grade combination, one
item per source, one item per checkpoint. A fact is the exception: the writer makes it as one
child item of the ledger (row 4).

---

## 2b. One parent per run (normative)

**Every research run is exactly one parent item, with everything it creates beneath it.**

```
[STUDY] <study slug> — <question>          ← the single root, one per run
├── [CHARTER] …                            ← child
├── [LEDGER] Facts                         ← child; one child item per fact, titled `F12 — …`
│   ├── F1 — …  F2 — …  …                  ← children of the ledger (the writer makes these)
│   └── (legacy: facts F1–F15 of an older run may be comments on this item instead)
├── [D1] …  [D2] …                         ← children
├── [T1.1] …  [T2.1] …                     ← children (grandchildren of the root)
├── [S1] …                                 ← children
└── [REPORT] …                             ← child, created last
```

Why one root:

- **Deleting or archiving a run is one operation.** Without it, a finished study leaves
  orphan items scattered in the project forever, and no one can tell which items belong to
  which run.
- **A run's owner is the root's assignee**, so "who is running what" is one filter.
- **`study:<slug>` becomes redundant** for object grouping — the tree carries it. Keep the
  label only if you need cross-project grouping.

### The caveat, measured

The project issue list has a child filter (`parentId`) but **nothing excludes children from it**:
`GET /projects/<key>/issues` without `parentId` returns every issue flat, children included (§2c).
So a tree does **not** de-clutter the board — the tree is for ownership and lifecycle, not for
hiding.

Consequence: a ledger of 186 facts is 186 more rows in the flat list, next to the work. That is
the cost of facts as items (§3). A top-level view is built by the reader (§2c). With facts as
children, one run's tree is 4 + k + n + f items: the root, the charter, the ledger, the report,
k decision items, n task items and f fact items (spike items not counted).

**Depth.** itsaplan carries `parentId` on issues and enforces a depth cap
(`MAX_SUBTASK_DEPTH`). Keep the tree two levels deep — root → item — and put
task-under-workstream detail in the task's name prefix (`[T2.1]`), not a third level.
The fact items are the exception: they sit under the ledger, so they are three levels deep
(root → `[LEDGER]` → fact). The writer creates them there. This repository does not contain
`MAX_SUBTASK_DEPTH`, and no run has measured the live cap at that depth. **Not verified.**

### Creating it

1. Create the root first; everything else needs its id.
2. Pass `parentId: <root id>` on every subsequent `create_issue`.
3. Verify one child came back with `parentId` set before creating the rest — a silent drop
   leaves orphans that are invisible until audit. Check it with `get_issue`: the create reply
   omits `parentId` (§2d).

## 2c. The project issue list

Verified live against itsaplan on 2026-12-18. The contract's list operation,
`GET /projects/{projectKey}/issues` (MCP `list_issues`), takes `parentId`, `limit` (1–500),
`sort`, `dir` and `createdTo`. It has no cursor and no option that leaves children out.

- **With no `parentId`, the list is flat and includes sub-items.** Of the newest 500 APIPE
  rows, 451 have a parent.
- **`parentId` returns one item's children.** The list then holds only that item's children.
  This is the child filter.
- **Nothing excludes children from a list.** A top-level-only view has to be built by the
  reader: keep the rows whose `parentId` is null.
- **Paging.** `list_issues` returns at most 500 rows and has no cursor. The adapter pages with
  `sort=created` and `dir=desc`, and sets `createdTo` to one millisecond past the oldest
  `createdAt` read so far (`createdTo` is exclusive). Rows that share that millisecond are
  de-duplicated by ID.

## 2d. Reading items back, and linking them

- **`create_issue` does not return `parentId`.** Its reply omits it; `get_issue` returns it.
  Read the item back with `get_issue` and check `parentId` before relying on the item being a
  child. The itsaplan adapter does this for every child it creates (`createChildNode`).
- **`link_issues` kinds.** The request takes five kinds: `blocks`, `blocked_by`, `relates`,
  `duplicates`, `duplicated_by`. The reply reports one of `blocks`, `relates` or `duplicates`,
  with `direction` `outward` or `inward`. The fact writer makes one `relates` link from a
  fact's item to each issue its `Cites` field names. A link joins two items, so a `Cites` key
  that is not an item in the store refuses that fact. The writer names the fact and the key, and
  creates nothing for the fact (§3). The store's link operation makes no
  second link when one already joins the two items (FR-122, FR-128).
- **Whether the UI draws a `relates` link** on the cited issue is **not verified**. That is
  assumption A3, checked by spike APIPE-537, which has not been run.

## 3. Why facts are items

The one non-obvious call. The first version of this standard made each fact a comment on
`[LEDGER]`. The owner decided otherwise (spec DEC-001 in `specs/evidence-facts-items/spec.md`):
each fact is a child item of its ledger, linked to the issues it cites. The writer does this
now (FR-120 to FR-126).

What a fact item gives that a comment does not:

- **Queryable as a child.** `parentId` on the ledger returns its facts (§2c). A comment is not
  an issue: it has no `parentId`, no link and no key.
- **Linked to the issues it cites.** One `relates` link from the fact's item to each issue its
  `Cites` field names (FR-121). The cited issue can be followed to the fact.
- **Cited by key.** A report cites `F16 [APIPE-539]`, and the validator checks that the key
  names the item that holds F16 (FR-124, FR-125). For an item-held fact, a bare `F16` is a defect,
  because it names no item.

**The cost, kept.** A fact item is a child, and children appear in the flat project list.
Nothing excludes them (FR-134), so a ledger of 186 facts is 186 rows beside the work. Filter to
one item's children with `parentId`. A top-level view needs the reader to keep the rows whose
`parentId` is null (§2c).

**What the item form does not do.** Supersession of a fact, grade labels, and the volatile and
falsifier fields are **not built** for items (§7, §10). A changed claim under an existing ID is
refused, not superseded.

**Facts already held as comments.** A fact held as a comment (F1 to F15 of an older run) is the
legacy form. The validator still accepts it cited by its bare ID (FR-126). The writer refuses
an ID that is already a comment (FR-123), so it does not move a legacy fact into an item.

**What stays as it was.** A `[Dk]` decision is an item. The fact IDs it cites go in a comment on
it, so a decision reaches its facts through the ledger. Findings comments, counters comments and
the charter's status comment are comments, as before (§6, §7).

**If your platform has a better primitive, use it.** Confluence/Notion pages with inline
comments, or a wiki, hold the ledger natively and beat any issue tracker for it. The mapping
above is for teams whose system of record is already a tracker.

---

## 4. Naming grammar

Fixed prefixes, so an agent can find its own objects and a human can filter.

```
[CHARTER] <question, one line>              one per study
[WSn]     <workstream name>                 only if you also need the item
[Tn.m]    <task, imperative>                child of [WSn] if that exists
[LEDGER]  Facts                             exactly one per study
[Dk]      <the decision question>           one per decision the study must support
[REPORT]  <study title>                     one per study
[Sn]      <spike question>                  optional
```

**Fact items** (the writer's form, `post-facts.js --as-items`): the item's title opens with the
fact ID, then the claim: `F12 — <the claim, one sentence>`. The store puts the item in the
project's completed column (FR-132), so the writer passes no column. The body is one line per
field the writer has, and an empty field is left out (`fact-items.js`):

```
Grade:   <the grade the ledger records>
Sources: <url> (accessed YYYY-MM-DD)   "quoted passage" if load-bearing
Why:     <one sentence, tied to D3>
Affects: D3, D5
Detail:  <arithmetic, caveats>
Cites:   APIPE-272, APIPE-539
```

The writer writes no `Support`, `Falsifiers` or `Volatile` line, because the item body has no field
for them: those are **not built** for items. The skill's two grade axes (`Provenance` and
`Support`) are not written either. The writer records one grade, read from the ledger's `Grade`
or `Provenance` line. No script in this repo reads `Support`.

**Legacy form: a fact held as a comment** (what `post-facts.js` writes without `--as-items`). The
comment's body opens with the ID, and the fact is cited bare, as `F12`. It carries no `Cites`
line, so it gets no link:

```
**F12** <the claim, one sentence>

- **Grade:** <grade>
- **Sources:** <url> (accessed YYYY-MM-DD)
- **Why it matters:** <one sentence, tied to D3>
- **Affects:** D3, D5
- **Detail:** <arithmetic, caveats>
- **Falsifiers:** <what evidence would overturn this>
- **Volatile:** yes — re-verify by <date>
```

**Finding comments** use the skill's format verbatim:

```
[T1.1] Findings: <claim> -> F12 (primary/direct), one line per claim.
Gaps: <what was not found, and where you looked>
Calls used: 14
```

IDs are **sequential and monotonic across the whole study**; never reused, never
renumbered. `F12` and `F31` mean the same thing in every artefact.

---

## 5. Labels — the vocabulary

Created **once per project**, before the first run. A study that has to create its own
labels has already drifted.

| Label | Meaning | Cardinality |
|---|---|---|
| `prov:primary` `prov:secondary` `prov:inference` `prov:unknown` | fact's provenance axis | one per fact. **Not applied by the writer** (not built) |
| `sup:corroborated` `sup:direct` `sup:partial` `sup:contradicted` `sup:absent` `sup:unjudgeable` | fact's support axis | one per fact. **Not applied by the writer**, and no `Support` line is written (not built) |
| `volatile` | subject can change; carries a re-verify date | optional. **Applied by no script** (not built) |
| `decision` `spike` `open-question` `risk` | item roles | one per item |
| `ws:1` … `ws:n` | workstream grouping | one per task item |
| `study:<slug>` | which study an item belongs to | one per item |

The grade labels are a vocabulary, not behaviour of the writer. It applies no label to a fact item
or to `[LEDGER]`, so the grade a reader sees is the `Grade:` text of the item (or the `**Grade:**`
line of a legacy comment). Applying the labels is **not built**.

**Verified 2026-12-14.** `get_project` returns the caller's `permissions` and the project's
`labels`/`labelGroups`, so both are checkable before the first write. Label creation is gated by the
`labels.create` row in `permissions`, not by a role number. The 2026-12-10 role table (PASEOC 403 at
role 15; ESR and AZOJ 201 at role 20) is historical: it was measured on other projects. On APIPE the
caller's `permissions.labels.create` is true.

Provisioning labels is a setup step, done once per project. A run that discovers mid-flight that it
cannot label has already lost the mapping, so check the `labels.create` row in Phase 0.

---

## 6. Lifecycle — what happens, in order

```mermaid
flowchart TB
  A["project setup (once)<br/>create labels"] --> B
  B["Phase 1<br/>create CHARTER item<br/>create LEDGER item<br/>create D1..Dk items<br/>create Tn.m items"] --> C
  C["Phase 2<br/>task item → In progress<br/>post 1 findings comment<br/>post F* fact items under LEDGER"] --> D
  D["Phase 3 checkpoint<br/>append counters comment to CHARTER<br/>update task state"] --> E
  E["Phase 4<br/>create REPORT item<br/>Dk items → note coverage in a comment"] --> F
  F["Phase 5<br/>fact correction: not built (§7)<br/>REPORT item body = final report<br/>CHARTER status comment = closing"]
```

| Moment | Object | Operation |
|---|---|---|
| Setup | label set | create once |
| Phase 1 open | `[CHARTER]`, `[LEDGER]`, `[D1..Dk]`, `[T1.1..]` | create |
| Phase 1 open | charter body | set question, assumptions, effort/breadth/budget, accepted bias cost |
| Task claim | task issue | column → `In Progress` |
| Task end | task issue | **one** findings comment; column → `Done` |
| Any time | `[LEDGER]` (child) | post the fact's item once (`post-facts.js --as-items`); never edit it |
| Checkpoint | `[CHARTER]` | append counters comment (facts held, calls used, phase) |
| Correction | — | **not built** for items (§7). A changed claim under an existing ID is refused |
| Phase 4 | `[REPORT]` | create; `description` is the report |
| Close | `[CHARTER]` | append closing status comment incl. stop reason |

**Never:** edit a fact, comment or item; delete anything; renumber an ID; create a second `[LEDGER]`.

---

## 7. Update discipline — comments, not edits

The single most important operational rule, and the one v1 got wrong by omission.

| You want to change… | Do this | Not this |
|---|---|---|
| The charter's status | append a **comment** | edit `description` |
| A fact's claim, grade or cites | **Not built** for items: the writer refuses a changed claim under an existing ID, and no script writes a superseding item. A legacy comment fact is corrected by hand, with a supersession comment and a reply on the old one | editing the fact item, or its comment |
| A decision's rationale | append a **comment** with the new reasoning | rewrite the body |
| A task's brief | — | **nothing**. The brief is dispatch-time state; if it was wrong, say so in the findings comment |
| Derived totals | regenerate from the artefacts into a comment | hand-type into a body |

**Why.** A body edit is silent: the old text is gone, and a reader cannot tell whether the
number was always right or was corrected. Supersession is auditable. This is the same rule as
the skill's Rule 1, applied to the platform rather than the ledger.

**Verified:** itsaplan exposes `update_comment`, so the status comment can be edited rather
than spammed. That exception is deliberate and applies to **exactly one object per run**: the
charter's status comment. Everything else is append-only: comments are appended, and a fact
item is written once and not edited.

---

## 8. Anti-patterns

| Anti-pattern | What it costs | Instead |
|---|---|---|
| Posting a new run's facts in the legacy comment form | no key to cite, and no `relates` link to the issues the fact cites | child items under `[LEDGER]` (`--as-items`). The comment form is legacy |
| A fact item made by hand | no `relates` link, so the cited issue shows nothing. In this repo, the writer is the only caller of the link operation | `post-facts.js --as-items` |
| One issue per workstream | duplicates `[WSn]` prefixes already in names | labels `ws:n` |
| Editing a fact to correct it | audit trail lost; indistinguishable from always-wrong | for an item: **not built** (§7), so do not edit it. For a legacy comment: a supersession comment and a reply on the old one, by hand |
| Creating labels per run | label zoo; nothing filterable | one label set at project setup |
| Hand-typed totals in a body | stale the moment the next fact lands | regenerate into a checkpoint comment |
| Storing the report in the `[CHARTER]` | one unreadable mega-issue | separate `[REPORT]` issue |
| Burying spikes in the report appendix | nobody acts on them | `[Sn]` item with `spike` label |
| A second `[LEDGER]` because the first got long | two ID sequences; citations break | one ledger; split workstreams, not ledgers |

---

## 8b. When the store is the filesystem

There are three conventions in play. This document standardises A for itsaplan, and keeps C for
ledgers already written:

| Convention | Facts live | Used by | Verdict |
|---|---|---|---|
| A | issues under `[LEDGER]`, each linked to the issues it cites | the AZOJ origin study (145 issues, no links, no keys); this standard, with links and keys (§3) | origin: board-destroying. This standard: accepted, with the cost in §3 |
| B | **local files**; the tracker gets only scaffolding | the `evidence-study` run that produced this repo | acceptable, not portable |
| C (legacy) | comments on `[LEDGER]` | the legacy form (F1 to F15 of earlier runs) | legacy: still validates (FR-126). `post-facts.js` without `--as-items` still writes it |

Convention B is what an agent does when the skill says "external store" and it reaches for
the filesystem. It satisfies "the store is the memory" — the run survives context loss — but
it fails portability and human review: a teammate cannot see the ledger without repo access.

**Rule.** If the run's output is a repository artefact (code, a spec, a PR), files are the
right store and the tracker is a notification surface: `[CHARTER]`, `[Dk]`, `[Tn.m]`,
`[REPORT]` as issues, ledger as files, with a link in each issue. If the run's output is a decision
someone must read *in the tracker*, use convention A and keep files as an export.

Whichever you pick, **say which in the charter**, because the two produce different objects
and a reader must know where the evidence is.

## 9. Porting to other platforms

The mapping survives translation; only the primitives change.

| Need | It's a Plan | Linear | Jira | GitHub Issues |
|---|---|---|---|---|
| Ledger holder | issue `[LEDGER]` | issue `[LEDGER]` | issue `[LEDGER]` | issue `[LEDGER]` |
| Fact | child item of the ledger, titled with its ID (**built for itsaplan only**; the writer needs its child and link operations) | not built | not built | not built |
| Grade labels | project label ×2 | label ×2 | label ×2 | label ×2 |
| Mutable status | comment (or 1 PATCH'd comment) | comment | comment | comment |
| Supersession | not built for items (§7); a legacy comment: new comment + reply, by hand | new comment + reply | new comment | new comment + `cross-reference` |
| Dependencies | native `link_issues` / `unlink_issues` | `blocks` relation | `is blocked by` link | task list / `blocked` label |
| Report | issue `description` | issue | issue | issue or a `report.md` in the repo |

**Where the tracker is a poor fit**, and what to use instead: the ledger. If the team already
has a wiki or docs system, put `[LEDGER]` there as a page with comments, and keep only
`[CHARTER]`, `[Dk]`, `[Tn.m]` and `[REPORT]` as tracker issues. The writer does not do this:
facts are child items of `[LEDGER]` in itsaplan (§3), and a wiki-held ledger is **not built**.
The origin study's flat issues had no links and no keys. The item form keeps the child filter
and adds both.

---

## 10. What is verified, and what is inference

**Verified against the live instance (2026-12-10), all through `/api/mcp`:**

- `initialize` and `tools/list` succeed with `x-api-key`; the toolset is **248 tools**.
- `create_issue` requires `columnId`, `title`, `projectKey`; `parentId` creates a child
  (measured: child 86 created under issue 966, `parentId` set).
- `add_comment` (`201`) and `update_comment` both work; `delete_comment` removes a comment
  (measured: four scratch comments deleted, feed confirmed empty of them).
- `get_project` returns `columns`, `labels`, `labelGroups`, `customFields`, `permissions`.
- The project issue list returns every issue **flat** when no `parentId` is given. The 2026-12-10
  note that no parent filter exists is **superseded**: `parentId` filters (verified 2026-12-18, §2c).
- Verified 2026-12-18: of the newest 500 APIPE rows, 451 have a parent; `create_issue`'s reply
  omits `parentId` and `get_issue` returns it; `link_issues` takes five kinds (§2c, §2d).
- The issue list carries `snippet`, **not** `description`; the body needs `get_issue`.
- `list_issue_activity` has an **unmeasured** row cap above 100, newest first, with a `nextCursor`
  object (`{ts, id}`) that **does not advance when re-sent**.
- Comment bodies are **markdown**; a fact's ID is `**F1.7**`, not `<strong>F1.7</strong>`.
- A real 89-fact ledger round-trips: post, re-read, and a second post run is a no-op.
- Label creation is gated by the `labels.create` permission row in `get_project`, not by a role number (F3.5).

**Checked by tests, not live (2026-12-22):** the item writer makes one child item per fact, one
`relates` link per cited key, resumes a rerun and an interrupted write without a second item, and
refuses a duplicate, a changed claim and a missing cite (`fact-items.js`, `test-fact-items-writer.sh`,
against a fake of the store's four methods). The validator accepts the keyed form and rejects a bare
or wrong-key citation of an item-held fact (`validate-run.js`, `test-fact-items.sh`, on a files store).

**Inference (grade `inference`):**

- That 186 child items cost the board's readability — structural argument, not measured. The owner
  accepted the cost (§3).
- That the ledger belongs in a wiki on teams that have one — argued from primitives.

**Not verified:** whether comment bodies are indexed by `search_issues`. A fact may not be
findable by text without scrolling the ledger; the `[Dk]` → cited IDs → `[LEDGER]` path does
not depend on it, so check before relying on search as the query interface.

**Not verified, for items:** how the UI draws a `relates` link (assumption A3, spike APIPE-537,
not run); whether a fact item three levels deep (§2b) is inside the live depth cap.

**Not built, for fact items.** Each of these is absent from the writer. The feature's frame lists
supersession and the migration as non-goals (`specs/evidence-facts-items/frame.md`):

- **Supersession of a fact item.** A changed claim under an existing ID is refused. No superseding
  item and no reply are written.
- **Grade labels and the `volatile` label on items.** The writer applies none (§5).
- **The `Support`, `Falsifiers` and `Volatile` fields on items** (§4).
- **Moving a legacy comment fact into an item.** The writer refuses an ID already held as a comment (FR-123).
- **A wiki-held ledger** (§9).
