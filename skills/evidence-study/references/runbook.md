# Runbook — publishing an `evidence-study` run to It's a Plan

`<skills>` is the folder that holds the skills: the parent of the base directory of the skill that led here (`skills/` inside ckstack). Run commands from the project's root.

Reproducible recipe. Every command is copy-pasteable. Verified 2026-12-10 against the live
itsaplan instance (its origin is set in `ITSAPLAN_BASE`).

**What this produces.** One parent issue per run, with `[CHARTER]`, `[LEDGER] Facts`,
`[D1…Dk]`, `[Tn.m]`, `[REPORT]` beneath it, and every fact either as an append-only comment on
`[LEDGER]` (the legacy form, §3) or as a child item of `[LEDGER]` (the item form, §3). Ends with a
validator that fails the run if the report cites a fact that is not on the ledger.

**Drive the server through MCP.** itsaplan exposes a generated toolset at `<base>/api/mcp` —
248 tools, one per annotated route. Use it in preference to REST: tool names are the server's
own contract, so a study's scripts do not pin URL shapes.

---

## Contents

- Prerequisites
- Create the run root
- Create the scaffolding under the root
- Post the facts
- Write the report and link the decisions
- Validate before declaring it done
- The four traps that make a correct run look broken
- Known limits

## 0. Prerequisites

```bash
export ITSAPLAN_BASE="https://<your-itsaplan-origin>"    # required: the origin of your itsaplan instance
export ITSAPLAN_PROJECT="<project-key>"                    # a project KEY, not a uuid
export CKSTACK_DAEMON_HOME="${CKSTACK_DAEMON_HOME:-$HOME/.ckstack/store-daemon}"   # the store daemon's home
DAEMON_PORT="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["port"])' "$CKSTACK_DAEMON_HOME/config.json")"
```

The tracker key is held by the store daemon, which reads it from its own config at start. No shell,
file or command here holds it. A call goes to the daemon with its token (`$CKSTACK_DAEMON_HOME/token`)
and its port, and the daemon adds the key when it calls itsaplan. The daemon serves each configured
project at `http://127.0.0.1:$DAEMON_PORT/itsaplan/<project>/mcp`. One key spans projects; the project is
selected by key in the path or tool argument.

Placeholders: `<project-key>` is the project's key, and `<column-id>` is its Todo column id, read
from `get_project`. Column ids differ per project, so never hard-code one.

**MCP handshake.** JSON-RPC over POST. The daemon answers with one JSON reply, so read `result` from it. No
session header, no initialization state to carry between calls.

```bash
mcp() {  # mcp <tool> <json-args>; the token is read from its file, so it stays out of curl's arguments
  curl -s "http://127.0.0.1:$DAEMON_PORT/itsaplan/$ITSAPLAN_PROJECT/mcp" \
    -H @<(printf 'Authorization: Bearer %s\n' "$(cat "$CKSTACK_DAEMON_HOME/token")") \
    -H 'Content-Type: application/json' \
    -H 'Accept: application/json, text/event-stream' \
    -d "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",
         \"params\":{\"name\":\"$1\",\"arguments\":$2}}" \
  | python3 -c 'import json,sys; print(json.load(sys.stdin)["result"]["content"][0]["text"])'
}

mcp create_issue '{"projectKey":"<project-key>","columnId":<column-id>,"title":"probe"}'   # smoke test
```

**A request with the wrong `Accept` header returns `406`.** Both media types are required.

**Rate limit and latency.** Per key. On the reference host a single call took 7–11 s under
memory pressure and well under 1 s once the host was healthy — measure before concluding the
server is slow. Pace writes; the scripts default to 500 ms.

---

## 1. Create the run root

```bash
cat > /tmp/root.json <<'JSON'
{"projectKey":"<project-key>","columnId":<column-id>,"title":"[STUDY] <slug> — <question>"}
JSON
mcp create_issue "$(cat /tmp/root.json)"
```

`create_issue` requires `columnId`, `title` and `projectKey`. `get_project` returns the
project with its `columns` — a list of `{id, name}`:

```bash
mcp get_project '{"projectKey":"<project-key>"}' \
  | python3 -c 'import json,sys; print([(c["id"],c["name"]) for c in json.load(sys.stdin)["columns"]])'
# [(28, 'Backlog'), (29, 'Todo'), (30, 'In Progress'), (31, 'Done'), …]
```

Any column works — the tree carries the structure, the column carries state.

---

## 2. Create the scaffolding under the root

Children are created with `parentId`. There is no separate sub-issue call.

```bash
mk() {  # mk <title> <parentId> [body]
  local body="${3:-}"
  python3 - "$1" "$2" "$body" <<'PY' > /tmp/mk.json
import json,os,sys
print(json.dumps({"projectKey":os.environ["ITSAPLAN_PROJECT"],"columnId":int(os.environ["COLUMN_ID"]),"title":sys.argv[1],
                  "parentId":int(sys.argv[2]),"description":sys.argv[3]}))
PY
  mcp create_issue "$(cat /tmp/mk.json)" | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])'
}

LEDGER=$(mk "[LEDGER] Facts" "$ROOT" "Append-only. One child item per fact.")
REPORT=$(mk "[REPORT] <study title>" "$ROOT" "Body is the report.")
CHARTER=$(mk "[CHARTER] <question>" "$ROOT" "Assumptions, budget, status.")
```

Then one issue per decision and per task: `[D1] …`, `[T1.1] …`. The `[Bracket]` prefix is a
convention the validator depends on — write it with the brackets.

**Re-parent existing issues** with `bulk_update_issues`; `parentId` is the field.

---

## 3. Post the facts

### Save each return first

A worker's return is in the lead's inbox, not in its reply. Save each return into its WS file before
posting. `--project` is the project key in `ITSAPLAN_PROJECT`:

```bash
# bounded: at most 45000 ms; a pending result means call it again
bun <skills>/store-contract/scripts/inbox.ts wait --lead "$LEAD" --tasks "$TASK_IDS" --timeout-ms 30000 --project "$ITSAPLAN_PROJECT"
# $FILE is a returned entry's file from that result; this saves its text and acknowledges nothing
bun <skills>/store-contract/scripts/inbox.ts read --lead "$LEAD" --file "$FILE" --to <repo>/WS1.md --project "$ITSAPLAN_PROJECT"
```

Then post the facts with the script below. Pass `--as-items` for a new run: each fact becomes a
**child item** of `[LEDGER]`, described in the item form below. Without the flag the same command writes
the **legacy form**: each fact is an append-only comment on `[LEDGER]`.

```bash
scripts/post-facts.js \
  --ledger <repo>/LEDGER.md \
  --extra <repo>/WS1.md \
  --extra <repo>/WS2.md \
  --node "$LEDGER" --store itsaplan --project "$ITSAPLAN_PROJECT" --as-items
```

Handles `### F12 Title` and compound `### F1.7/F1.8 Title`. Idempotent in both forms: it reads the ledger
first and writes only the facts that are absent, so re-running after a timeout is safe.

**Legacy form: fact comment shape** (markdown — the body is markdown, not HTML. The item form's body is listed under *Item form* below):

```
**F1.1** <the claim, in full>

- **Grade:** V — <source and locator, as the ledger recorded it>
- **Sources:** <url> (accessed YYYY-MM-DD)
- **Why it matters:** <one sentence, tied to D3>
- **Detail:** <arithmetic, caveats>
```

The source ledger's own field names are `Grade:`, `Sources:`, `Why it matters:`,
`Detail:` and `Caveat:`. The script passes those through rather than translating them: the
ledgers in `references/evidence-study-review/` carry the **single `Grade:` axis**, and emitting a
`Support:` value the ledger never recorded would be a claim the evidence does not make.

**Titles and fields wrap in the source markdown.** 36 of the 76 headings in the reference
ledger run onto a second line before the first field, and most `Detail:` values wrap too.
Reading only the heading's first line truncates half the claims mid-sentence — the parser
consults the following lines until it meets a `Name:` field or the next heading.

### Record and acknowledge each return

After the facts are posted, record each return on its task node, then acknowledge it. The daemon refuses
the ack unless the note is on that node, so the return stays unread until this step:

```bash
# 1. Record the return on its task node with the study store tool store_append_note:
#    {"nodeId":"<taskId>","body":"return <file> saved to WS1.md","store":{"kind":"itsaplan","project":"<project-key>"}}
#    Its result's id is NOTE_ID.
# 2. Acknowledge it, with that note's id:
bun <skills>/store-contract/scripts/inbox.ts ack --lead "$LEAD" --file "$FILE" --note "$NOTE_ID" --project "$ITSAPLAN_PROJECT"
```

`inbox.ts list --lead "$LEAD"` shows each return as `unread` or `read`.

---

### Item form: facts as child items

`post-facts.js --as-items` (itsaplan only) posts each fact as a **child item** of `[LEDGER]`
instead of a comment. The store picks the item's column (the completed column), so the writer
passes none. The title carries the fact's ID; the item is cited by its key.

```bash
scripts/post-facts.js \
  --ledger <repo>/LEDGER.md \
  --extra <repo>/WS1.md \
  --node "$LEDGER" --store itsaplan --project "$ITSAPLAN_PROJECT" --as-items
```

- **Title and body.** The title is `F16 — <claim>`. The body carries the `Grade:`, `Sources:`,
  `Why:`, `Affects:`, `Detail:` and `Cites:` fields the ledger recorded; an empty field is left out.
- **Citation.** The fact is cited by its key as `F16 [APIPE-539]`, where `APIPE-539` is the item's
  identifier. A bare `F16` for an item-held fact is a defect in `validate-run.js`, because it has
  no link to the item. A bare `F16` still counts for a fact held as a comment.
- **Links.** Each key in the fact's `Cites:` field gets one `relates` link from the fact's item to
  that issue (`link_issues`; see [the object model](itsaplan-object-model.md) §2d). A key the store
  does not hold as an item refuses the fact.
- **Rerun.** The writer reads the whole ledger tree first, and writes nothing if that read is
  partial. A rerun creates no item and no link that already exists. A run that stopped after it
  created an item and before it linked the item is completed by the next run, which finds the item
  by its title and adds the link, with no second item.
- **Refusals.** A fact is refused, and nothing is created for it, when it is already on the ledger
  as a comment, when two or more items hold its ID, when an item holds its ID under another title,
  or when a `Cites:` key is not an item in the store. The other facts are still written, and the
  command exits `1`. Entries whose ID is not a fact ID (source entries) are skipped.

## 4. Write the report and link the decisions

**Docs store (the default on itsaplan).** Create the map first, with no parent, then the report
as its child. The map holds no facts; it holds the reading order, the links and the
`## Decision register` table. The `[REPORT]` issue is a pointer with no body.

```bash
mcp create_document '{"projectKey":"<project-key>","title":"Study map — <question>","content":"<map markdown>"}'
mcp create_document '{"projectKey":"<project-key>","title":"Report — <question>","content":"<report markdown>","parentId":<MAP_DOC_ID>}'
mcp update_document '{"projectKey":"<project-key>","documentId":<ID>,"version":<version read with get_document>,"content":"<new markdown>"}'
```

Each update sends the version it read; a stale version is refused (F13). Both `content` fields are
capped at 250,000 characters (F12).

**Issue-body store (legacy).** A report body is `description`, and it must be set with `update_issue` — the **list** endpoint
returns only a `snippet`, so a validator reading citations off a list row always finds zero.

```bash
python3 - > /tmp/rep.json <<'PY'
import json
print(json.dumps({"issueId": INT_REPORT_ID,
                  "description": open("REPORT.md").read()}))
PY
mcp update_issue "$(cat /tmp/rep.json)"

for D in $DECISION_IDS; do
  mcp add_comment "{\"issueId\":$D,\"body\":\"Evidence: facts are child items of **[LEDGER] Facts** (a legacy run holds them as comments).\"}"
done
```

---

## 5. Validate before declaring it done

```bash
bun <skills>/evidence-study/scripts/validate-run.js \
  --project "$ITSAPLAN_PROJECT" --root "$ROOT" \
  --map-doc "$MAP_DOC" --report-doc "$REPORT_DOC" \
  --base "$ITSAPLAN_BASE"
```

`--report-doc` may be omitted when the report is the `Report` child of the map. Without
`--map-doc`, the older issue-body check runs.

| exit | meaning |
|---|---|
| `0` | one root, scaffolding present, every cited fact on the ledger |
| `1` | defects printed as `DEFECT:` lines — **the run is not deliverable** |
| `2` | usage or connection error |

Checks: root exists and has no parent · exactly one `[CHARTER]`/`[LEDGER]` (and `[REPORT]`,
unless the report is a doc) · no duplicate fact IDs · **every fact the report and the map cite
exists as a ledger comment or item**, and a keyed `F16 [KEY]` names the item that holds it, with
a bare `F16` a defect for an item-held fact · every `[Dk]` carries a `[LEDGER]` pointer comment ·
with `--map-doc`:
the register has a row per `[Dk]` and no extra row, every status is one of `proposed`,
`accepted`, `superseded`, `open`, and a superseded row names `replaced by Dn`.

The citation check is the one that catches the failure this runbook exists for: findings in
files, nothing in the tracker.

---

## 6. The four traps that make a correct run look broken

Each of these was hit and measured on 2026-12-10. All four fail *silently* — the script
reports success while doing the wrong thing.

| Trap | Symptom | Fix |
|---|---|---|
| **`limit` cap at 100 is unproven above 100** | a ledger of 89 facts reads as 14. The only cap test covered `list_issues_all_projects`, which returned 500 rows at `limit=500`; the per-project and feed caps were not measured above 100 | pass `limit=500`; compare the rows returned with the expected total; check `nextCursor` and say so when the read is partial |
| **`nextCursor` does not advance** | paging loops forever on the same rows | do **not** page; read one large page and match by ID |
| **Comment bodies are markdown** | `**F1.7** …` does not match a `<strong>`-only regex, so every fact looks absent and the whole ledger is re-posted | match `**`/`__` as well as `<strong>` |
| **The issue list has no `description`** | the report cites 119 facts but the validator counts 0 | `get_issue` for the body; never read `description` off a list row |

---

## 7. Known limits

- **Project issues are returned flat unless filtered.** `parentId` returns one item's children, but
  nothing excludes children from a list: a 500-issue project reports 500 rows regardless of nesting.
  A top-level view is built by the reader ([object model](itsaplan-object-model.md) §2c). The tree
  is for ownership and lifecycle, **not** for de-cluttering a board. The item form makes each fact a child, so a
  ledger of 186 facts is 186 rows beside the work. The legacy form kept facts as comments, which are not issues and
  do not appear in the list.
- **The issue list's cap above 100 rows is unmeasured, and it cannot be paged** (see trap 2). The
  only cap test covered `list_issues_all_projects` (500 rows at `limit=500`). The per-project and
  feed caps were not measured above 100, so a project with more than 100 issues may under-report
  in the validator, which warns rather than pretending.
- **Comment text is markdown.** Anything rendering a fact into HTML (a tracker body, a PDF)
  must convert; do not assume HTML passes through.
- **Deleting a comment is permanent.** Use `delete_comment` only for scratch rows you posted
  yourself — a fact is superseded, never deleted.