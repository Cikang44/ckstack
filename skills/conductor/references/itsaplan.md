Verified 2026-12-11 against the live itsaplan MCP (tools/list, 248 tools) and paseo-plane dedc832 for the existing adapter. Facts: /tmp/conductor-study/LEDGER.md F3.x, F5.x.

## Operations

Parameters appear only where the ledger quotes them (F3.1). "Params not read" means the schema was not read for this file, so no parameter is assumed.

| Tracker operation | itsaplan mechanism | Status | Fact |
|---|---|---|---|
| read item | `get_issue`, params not read. Adapter: `GET /issues/{id}` (itsaplan-api.ts:207-211) | native | F3.1, F3.11 |
| read comments | No comment-list tool. Adapter reads `GET /issues/{id}/feed` and keeps rows whose `kind` is undefined or `comment` (itsaplan-api.ts:163-170) | partial | F3.1, F3.10 |
| post comment with marker | `add_comment`, params `issueId`, `body`, `replyToId` (F3.1). The marker goes in `body`. The adapter's writer uses REST `POST /issues/:id/comments` (F5.16) | partial | F3.2, F3.11, F5.16 |
| idempotent write | Absent. Neither `add_comment` nor `create_issue` takes an external id. Built as a marker lookup (see Idempotency). A re-post without a lookup creates a duplicate (F5.14) | absent | F3.2, F3.11, F5.14 |
| set state or column | `move_issue`, params not read (`update_issue` is also listed) | native | F3.1, F3.11 |
| set and read labels | Set: `bulk_add_issue_labels`, or `labelIds` on issue tools. Read: `GET /projects/{key}`, cached (itsaplan-api.ts:186-205, 244-247) | native | F3.1, F3.6, F3.11 |
| who may create labels | `create_label`. Gate is `permissions.labels.create` in `get_project` (see Labels and permissions) | native | F3.1, F3.5 |
| change feed | `list_issue_activity` and `get_project_activity`. Both exercised: the project feed cursor (F5.15) and the issue comment window (F5.14) | partial | F3.1, F3.4, F5.14, F5.15 |
| webhooks | `create_webhook`, `list_webhook_event_types`, `list_webhook_deliveries`. Comment event types are listed (F5.9) | native (documented) | F3.1, F3.7, F3.8, F5.9 |
| read document | `get_document`, params not read | native | F3.1, F3.11 |
| write document with version | `update_document`, where `version` is required. `list_document_revisions` lists history | native | F3.1, F3.11 |
| detect an incomplete read | None. List results are bare arrays with no total or hasMore | absent | F3.10, F5.1 |

## Idempotency by marker

The adapter writes its key into the body and checks for it before posting (F3.2). Two forms are involved:

- Header, for readers (C6, F1.5): `[role:<role>][run:<run>][seq:<n>]`.
- Match key, for the lookup: `<!--paseo:run:<id>:role:<role>:<seq>-->`. The adapter's `hasMarker` tests `body.includes("<!--" + key + "-->")` (itsaplan-api.ts:420-422). The header alone does not match. Matching is a substring; the writer check matched it (F5.16).

One write:

1. Read one page of the item's feed (see Reading the feed).
2. If a row's body contains the match key, return that row and do not post.
3. Otherwise post with `add_comment`, with the header and the match key in `body`.

Observed (F5.14, S-002): the marked comment was re-posted without a lookup, and the marker then appeared twice.

Cost: every write reads the feed. The lookup covers only the page it read. A marker older than that page is not found, so step 3 posts a second comment. The window was measured for `list_issue_activity` (F5.14), not for `GET /issues/{id}/feed`, which the adapter reads. Two writers that both miss can both post. The outbox (F1.6) is the only serialiser named, and its concurrency was not tested.

## Reading the feed

- Tool exercised: `get_project_activity`, with `limit` 2 and `cursor` set to the prior `nextCursor` (F3.4). The cursor is honoured on a second page (F5.15; Q2).
- Observed (F3.4): re-sending the cursor returned the same rows and the same `nextCursor`. F5.15 is recorded as resolving F3.4; the second page returned new rows.
- Rule: read one page, match the marker, and stop. Never loop on `nextCursor`. A miss means only that the marker is not in the window, not that the comment does not exist.
- The probe used `limit` 2. The adapter's lookup sends no `limit` and no cursor, so its window is whatever one `GET /issues/{id}/feed` returns (itsaplan-api.ts:163-170, 297-306). The server does not state that size (F3.10), and the feed route's window is unmeasured (F5.14 tested `list_issue_activity`).

## Truncation

- itsaplan gives no incomplete-read signal. List endpoints return bare JSON arrays with no total, no hasMore and no cursor (F3.10, F3.3, F5.1).
- The claim that the list endpoint "caps a page at 100 rows" is contradicted for `list_issues_all_projects`, which returned 500 rows at `limit` 500 (F3.3, F5.1). The feed cap of 100 in ckstack/skills/store-contract/references/itsaplan-adapter.md:57 was not re-tested above 100 rows; the feed cap is unmeasured (F5.10).
- The per-project list has no cap up to 151 rows. On a 151-issue project it returned every row up to the requested limit (F5.10, F5.15; Q3). Above 151 is untested. The earlier runs of 74 and 77 rows were below 100 (F3.3, F5.1).
- Detection rule: request a `limit` larger than the expected set. If the row count equals `limit`, report the read incomplete and re-read with a larger `limit`. This errs toward "incomplete" when a set is exactly `limit` rows, which is the safe direction.
- Limit of the rule: a server cap below the requested `limit` returns fewer rows than `limit`, and the rule then reports complete. Catching that needs an expected count from a second source. The ledger names no count endpoint (open question 3).

## Labels and permissions

- Labels have no sub-resource. They come embedded in `GET /projects/{key}`, cached per project (F3.6; itsaplan-api.ts:186-205). `get_project` returned 23 labels live (F3.6).
- Creating a label is a permission row, not a role number. `get_project` returned `permissions.labels.create = true` for the owner key, and `list_roles` returned one role, Member (F3.5). Only the owner key was tested. No label was created and no denial was reproduced (F3.5).
- Contradicted note: ckstack/skills/store-contract/references/itsaplan-adapter.md:14 says label creation "needs project role 20 (Admin)" and that role 15 returns 403. F3.5 contradicts it. paseo-plane src/main.ts:174 says itsaplan has no member list or role numbers (F3.5). Do not use the role-20 rule. Check `labels.create` in `get_project` for the key in use.
- A label the key cannot apply is logged and skipped, not fatal (C7; F1.7).

## Webhooks and automations

- Documented: outgoing webhooks with signed payloads, retries and a delivery log (/home/cikang/workspace/itsaplan-live/README.md:117; F3.8). Documentation only. No server source was read.
- The envelope carries no workspace identity, so the adapter must recover the workspace from the route or the headers (F3.7). Listed event types are `issue.created` and `issue.updated`, both with full payloads (F3.7).
- Comment events are listed: `comment.created`, `comment.updated` and `comment.deleted` (Q1, F5.9). Delivery of comment events is untested.
- The adapter's verifier is at paseo-plane src/main.ts:363-364 (F3.8).
- A state change can trigger automatic assignment and agent schedules natively (/home/cikang/workspace/itsaplan-live/README.md:70, 94-95; F3.9). A conductor trigger on the same state change can fire alongside an itsaplan-side automation. Documentation only.
- Unverified: whether the server signs deliveries as documented (F3.8; Q5).

## Known defects in the existing adapter

- `listComments` (paseo-plane src/adapters/itsaplan-api.ts:215-223) reads the whole feed and returns `items.slice(0, limit)` with `nextCursor: null`. The read is not paged. A caller given a `limit` gets a cut page that reports end of feed (F3.10).
- The marker lookup `findCommentsByExternalId` (itsaplan-api.ts:297-306) uses the same unpaged `readFeed` (itsaplan-api.ts:163-170). If the server truncates that GET, the lookup misses and the write posts a duplicate. Not tested on the feed route. The window is real for `list_issue_activity`: a one-page read at the default size missed the oldest marked comment (F5.14).
- `findWorkItemsByExternalId` (itsaplan-api.ts:356-362) lists issues with `?limit=200` and filters on the key, with no check for a full page.
- Writer key form: checked by S-003 (Q6, F5.16). The writer's body contains the key in the `<!--key-->` form that `hasMarker` checks, and a substring check matched. `hasMarker` itself was not called.

## Open questions

Q1 to Q4 and Q6 are answered; Q5 is moot, because the runtime polls and uses no webhook receiver (D3, closed). Each answer is marked under its question.

1. **Comment events in webhooks (F3.7).** Run `list_webhook_event_types`. If no comment event is listed, the answer is no. If one is, subscribe a test endpoint to it on a scratch project, post one marked comment, and expect one row in `list_webhook_deliveries`.
   **Result (S-001, 2026-12-11, read-only):** Yes. `list_webhook_event_types` with `projectKey: "<project-key>"` lists 11 events, three of them comment events: `comment.created`, `comment.updated`, `comment.deleted` (group `comment`). The other events are `issue.created`, `issue.updated`, `issue.deleted`, `issue.assigned`, `issue.state_changed`, `issue.label_changed`, `issue.link_changed` and `agent_run.finished`. The call needs `projectKey`; without it the call returns HTTP 404 `Not found`. Delivery behaviour is not yet checked (that is S-002 onward).
2. **Feed cursor: ignored or end of feed (F3.4).** Call `get_project_activity` with no cursor, then with a cursor older than the oldest row. If the second call returns the first call's rows, the cursor is ignored. If it returns none, the cursor is treated as end of feed.
   **Result (S-002, 2026-12-11, project `SCRATCH115`, limit 5):** The cursor is honoured, not ignored. No cursor returned ids 2174, 2170, 2169, 2168, 2167 with `nextCursor` `{ts: 2026-12-11 08:29:08.929766+00, id: 2167}`. Passing that cursor returned 2166 to 2162, with no overlap. A cursor older than the oldest row (`ts` 2000-01-01, `id` 0) returned zero items and `nextCursor` null. That empty page is the normal end of a newest-first feed, so this test does not show the cursor being ignored (F5.15).
   Status: **answered** (F5.15).
3. **Per-project list above 100 rows (F5.1).** On a project with more than 100 issues, call `list_issues` with `limit` 150. Exactly 100 rows means a cap. 150 rows means no cap at that size. Count rows, not pages.
   **Result (2026-12-11, project `SCRATCH115`, 151 issues, from `get_project_stats`; the 150 issues were created for this test; F5.10, F5.15):** No cap at this size. `list_issues` returned 100 rows at limit 100, 150 at limit 150, 151 at limit 151, and 151 at limit 200 (all issues). Each row set had distinct ids.
   Status: **answered up to 151 issues.** Above 151 is untested.
4. **Marker window (F3.4, F3.10).** Read the schema of `list_issue_activity` for its issue scope and page limit. On an issue with more comments than one page, check whether the marker on the oldest comment is found by one page.
   **Result (S-002, 2026-12-11, issue `SCRATCH115-1`, 50 comments then 1 re-post; F5.14):** Schema: `list_issue_activity` takes `issueId`, `limit` 1 to 100 (default 25), `cursor`, `filter` (`comments`, `history`, `worklog`) and `order` (`desc` default). Issue scope is one issue per call. The oldest marked comment (id 2120) was on the page reached at each limit. Pages with `filter: comments`: limit 25 desc gave 3 pages, oldest on page 3, so a one-page read at the default size does not find it. Limit 10 desc gave 6 pages, oldest on page 6. Limit 100 gave 1 page, which contains it. Limit 10 asc gave 6 pages, oldest on page 1. Every run returned 51 entries, all distinct, with `nextCursor` null at the end. Marker copies: 2 (ids 2120 and 2170, the re-post). The re-post was a second copy of the key, so a writer that re-posts without a prior lookup creates a duplicate.
   Status: **answered** for `list_issue_activity` (F5.14). The window of `GET /issues/{id}/feed`, which the adapter reads, is untested.
5. **Server signing (F3.8).** On a staging instance, create one webhook, capture a delivery, and check for a signature header. Recompute it over the raw body. Absent or mismatched means the documented signing is not confirmed.
   **Result:** not done. Status: **not answered.**
6. **Writer emits the match key.** Post one marked comment on a scratch issue, read the body back, and check for `<!--paseo:run:<id>:role:<role>:<seq>-->`.
   **Result (S-003, 2026-12-11; F5.16):** The writer's own functions are `withMarker` (`paseo-plane/src/adapters/itsaplan-api.ts:414`) and `roleMessageExternalId` (`src/role-messages.ts:231`). They produced the body `S-003 writer round-trip check (scratch)\n\n<!--paseo:run:115:role:researcher:1-->`. The adapter's write is `POST /issues/:id/comments` (`itsaplan-api.ts:262-275`). I sent that exact body via REST to `SCRATCH115-1` and got HTTP 201 (comment id 2174). Read back through `list_issue_activity`, the body matched byte for byte, and the key appeared once. Caveat: the marker check here was a plain substring match on the same literal that `hasMarker` uses, not a call into `hasMarker` itself. Also, the S-002 marker used one newline before the marker, while the writer uses two. Matching is a substring, so this does not change the lookup.
   Status: **answered**, with the caveats above.
