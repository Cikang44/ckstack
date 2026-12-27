# The itsaplan solution

`<skills>` is the folder that holds the skills: the parent of the base directory of the skill that led here (`skills/` inside ckstack). Run commands from the project's root.

The project's tracker. Choose it when the project has an itsaplan project and its studies or work items should live there. It needs a project key and an origin; a session also names the file holding the project's key (`--key-file <path>`, or `keyFile` on the MCP server's `store` argument). The key's value is never printed.

Code: `adapter.js` in this folder. Its operations are in [../references/store-contract.md](../references/store-contract.md), section 4.

Loaded on demand from `SKILL.md`. Read this when publishing a run, when a write fails, or when a validation result does not make sense.

If the store is a project-management platform, the object mapping is **normative** and lives
in `references/itsaplan-object-model.md`: one `[STUDY]` root, `[CHARTER]`/`[LEDGER]`/`[REPORT]`
as children, decisions and tasks as children, and **every fact as a child item of `[LEDGER]`**, linked to
each issue its `Cites` field names. A legacy run holds its facts as append-only comments on `[LEDGER]`. A fact is
never a file on the orchestrator's disk.

Two facts that decide the shape, both measured:

- itsaplan returns a project's issues flat. A `parentId` filter returns one item's children, but nothing excludes
  children from the list: a ledger of 186 facts adds 186 cards beside the work. The tree is for ownership, not for
  de-cluttering. The fact items accept that cost (DEC-001), for the `relates` links and the keyed citations they give
  (see the object model, §3).
- Label creation is gated by the **`labels.create` permission row** in `get_project` permissions,
  not by a role number. Check that row in Phase 0, not after the first fact. Evidence: the
  itsaplan ledger, F3.5.

### Files are not the store

Findings written to the orchestrator's filesystem satisfy "the store is the memory" and fail
the reason the study exists: a human cannot read the evidence without repo access. If you
must keep files, say so in the charter **and** link them from `[REPORT]`. Default: items and comments in the store.

### Validate before calling the run complete

```bash
bun <skills>/evidence-study/scripts/validate-run.js --project <projectKey> --root <issueId> \
  --base <origin> [--map-doc <docId> --report-doc <docId>]
```

Exit `1` means the run is **not deliverable** — it prints `DEFECT:` lines. It checks: exactly
one root with no parent; one each of `[CHARTER]`/`[LEDGER]`/`[REPORT]`; no duplicate fact IDs;
**every fact the report cites exists as a ledger comment or child item**; a keyed `F16 [KEY]` names the item that holds it, and a bare `F16` is a defect for an item-held fact; every `[Dk]` carries a `[LEDGER]`
pointer comment. The fourth check is the one that catches findings-in-files. With `--map-doc`, the map and its
decision register are checked, and the report is read from Docs; the `[REPORT]` issue is then
only a pointer. The map's register must match the `[Dk]` issues one for one.

Run it before Phase 4's report is considered final. A run that cannot pass it has not stored
its evidence.

### Helper scripts

| Script | Purpose |
|---|---|
| `<skills>/evidence-study/scripts/post-facts.js` | Parse a markdown ledger (compound `F1.7/F1.8` headings expand to one fact each; wrapped titles and fields are continued properly). With `--as-items` (itsaplan only): each fact is a child item of `[LEDGER]` titled `F1.7 — claim`, created with `createChildNode`, with one `relates` link through `linkNodes` to each `Cites` key; a key that is not an item refuses that fact, and the command exits 1. Without the flag (legacy): each fact is appended as a comment through `appendNote` (an MCP `add_comment`). Both forms are idempotent: they read the ledger first and write only what is absent, and stop if that read is incomplete. |
| `<skills>/evidence-study/scripts/validate-run.js` | The completeness check above, through the store contract. Runs under bun (`bun`, not `node`: its store imports are TypeScript). |
| `<skills>/store-contract/scripts/study-store.ts` | The store contract in code: `createStore({kind: 'itsaplan' \| 'files'})` with the seven operations of `../../store-contract/references/store-contract.md`. `--self-test` runs the files adapter. `--init <dir>` and `--seed <dir> <seed.json>` create a files store. The files adapter keeps Markdown bodies with frontmatter, and a SQLite FTS5 index derived from them (`index.sqlite`). |
| `<skills>/evidence-study/scripts/test-files-store.sh` | Runs the validator on a files-store fixture with no service: one clean study that must pass, and three seeded defects that must each fail. |

**Drive itsaplan through MCP, not REST.** The server exposes a generated toolset at
`<base>/api/mcp` — 248 tools including `create_issue`, `list_issues`, `add_comment`,
`update_comment`, `list_issue_activity` and `delete_comment`. Posting JSON-RPC and reading the
`data:` lines of the SSE response is all a client needs; there is no session to carry. Pinning
tool names follows the server's own contract, where pinning REST paths would not.

Two itsaplan behaviours that will silently corrupt a ledger if assumed away:

- **The issue feed is newest-first.** Its row cap is **unmeasured, not contradicted**. The only
  cap test covered `list_issues_all_projects`, which returned 500 rows at `limit=500`. The
  per-project and feed caps were not measured above 100, so a 100-row cap is still possible:
  compare the row count with the expected total. A `nextCursor` object does **not** advance when
  re-sent. Read one large page and match on the fact ID in the body; do not loop on the cursor.
- **A comment body is markdown**, so a fact's ID is `**F1.7**` at the start of the text, not a
  `<strong>` element. A matcher that assumes HTML finds nothing and re-posts the whole ledger.

Rate limit on itsaplan: per API key, so pacing matters more than batching. Pace writes at
~0.4 s. The step-by-step recipe — the MCP handshake, column ids from `get_project`, and the
four traps that make a correct run look broken — is `references/runbook.md`.

## Publishing and validating (moved from SKILL.md)

The tools read and write through the store contract (`<skills>/store-contract/scripts/study-store.ts`). Pick the store with
`--store itsaplan` or `--store files --store-dir <dir>`. For itsaplan, the object mapping
is in `references/itsaplan-object-model.md` and commands are in `references/runbook.md`. Two facts
decide the shape of an itsaplan run: issues come back flat, and nothing excludes children from the list, so a tree does not de-clutter; and label
creation is gated by the `labels.create` row in `get_project`, checked in Phase 0.

Validate before the report is final. Two checks, both dependency-free:

| Script | Checks | Exit 1 means |
|---|---|---|
| `<skills>/evidence-study/scripts/validate-run.js` | structure: one root, scaffolding, every cited fact on the ledger; with `--map-doc`, the map's citations, the decision register (status, replacement, matching `[Dk]` nodes) and the report document's citations; a sentence that calls a study or issue "current" must name a live node, unless a reply marks that note superseded. Any store. `--quotes` adds the quote check per fact (a network call per source; opt-in) | findings live in files, not the store |
| `<skills>/evidence-study/scripts/validate-quotes.js` | evidence: each fact's quoted span is still at its cited URL | a quote the source no longer contains, or a dead URL |

`validate-quotes.js` reports `verified` / `failed` / `unverifiable` separately, and a source that
cannot be quoted says `Quote: none — <why>`. A failed quote that has been triaged (a checker error, or a
substantively correct paraphrase) is recorded on the fact as `- **Quote check:** accepted — <reason>`, and
`validate-run.js --quotes` then accepts it. The quote logic lives in `<skills>/evidence-study/scripts/quote-check.js`. The rationale for the third outcome is not written down yet.
The adapter-specific behaviours that corrupt a ledger if assumed away (for itsaplan, the 100-row cap and
the stuck feed cursor), and the helper scripts, are in this file.
`<skills>/evidence-study/scripts/test-files-store.sh` runs the validator against a files-store fixture with no service behind it.

## Column writes

`setState(id, state)` moves a node to the column of its contract state through `POST /issues/{issueId}/move`, with the project's id. The column map is read from the project's columns once per store. Unknown states and bad ids are refused before any request. The inbox calls it on route, promote and cancel. Live use is not verified: no itsaplan key is configured on this machine.
