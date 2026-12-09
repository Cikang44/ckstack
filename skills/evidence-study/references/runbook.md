# Runbook — publishing an `evidence-study` run to Plane

Reproducible recipe for what was done to backfill project **ESR**. Every command is
copy-pasteable. Verified 2026-12-08 against Plane v1.5.1 at `plane.cikang.dev`.

**What this produces.** One parent item per run, with `[CHARTER]`, `[LEDGER] Facts`,
`[D1…Dk]`, `[Tn.m]`, `[REPORT]` beneath it, and every fact as an append-only comment on
`[LEDGER]`. Ends with a validator that fails the run if the report cites a fact that is not
on the ledger.

---

## 0. Prerequisites

```bash
export PLANE_BASE="https://plane.cikang.dev"
export PLANE_WS="paseo"
export PLANE_PROJECT="<project uuid>"          # ESR: 4158842a-c65d-4bb1-b949-4ea60ed0e127
export PLANE_TOKEN_FILE="/home/cikang/workspace/paseo-plane/.tokens/paseo"
export STUDY_SLUG="esr-v2"
```

**Check the bot's project role first.** Label creation needs **role 20 (Admin)**; role 15
gets `403 {"detail":"You do not have permission to perform this action."}`.

```bash
curl -s -H "X-Api-Key: $(cat $PLANE_TOKEN_FILE)" \
  "$PLANE_BASE/api/v1/workspaces/$PLANE_WS/projects/$PLANE_PROJECT/" \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); print("member_role:", d["member_role"])'
```

- `20` → continue.
- `15` → skip §2 (labels). Ask an admin to pre-create them, or run §2 from an Admin token.
  Everything else works at 15.

**Rate limit.** API-key bucket is **60 requests / 60s sliding**. The backfill is ~120 writes,
so pace at ~1 write/0.4 s or accept one backoff. `Retry-After` tells you how long.

---

## 1. Create the run root

```bash
ROOT=$(curl -s -X POST "$PLANE_BASE/api/v1/workspaces/$PLANE_WS/projects/$PLANE_PROJECT/work-items/" \
  -H "X-Api-Key: $(cat $PLANE_TOKEN_FILE)" -H 'Content-Type: application/json' \
  -d '{"name":"[STUDY] '"$STUDY_SLUG"' — <question>",
       "description_html":"<p>Effort: standard · Breadth: balanced · Store: this tree</p>",
       "priority":"high","state":"<completed-state-uuid>","assignees":[],"labels":[]}' \
  | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])')
echo "ROOT=$ROOT"
```

State UUIDs (ESR project):

| state | uuid |
|---|---|
| Backlog | `ea03ca8a-fb70-4063-b931-e561369ffa74` |
| Todo | `fe4cd2a8-6ff1-4a11-a846-a9e7e8ab8e8e` |
| In Progress | `00f00a6b-ffd6-4ce5-80f2-a88babdda11f` |
| Done | `23e74c45-5911-448d-9487-d3d14b349a92` |

---

## 2. Create the label vocabulary (once per project)

```bash
for L in prov:primary prov:secondary prov:inference prov:unknown \
         sup:corroborated sup:direct sup:partial sup:contradicted sup:absent sup:unjudgeable \
         volatile decision spike open-question risk "study:$STUDY_SLUG"; do
  curl -s -o /dev/null -w "%{http_code} $L\n" -X POST \
    "$PLANE_BASE/api/v1/workspaces/$PLANE_WS/projects/$PLANE_PROJECT/labels/" \
    -H "X-Api-Key: $(cat $PLANE_TOKEN_FILE)" -H 'Content-Type: application/json' \
    -d "{\"name\":\"$L\",\"color\":\"#60646C\"}"
done
```

Idempotent in practice: a duplicate name is rejected, which is the desired no-op.

---

## 3. Create the scaffolding under the root

```bash
mk() {  # mk <name> <parent-id> [extra-json]
  curl -s -X POST "$PLANE_BASE/api/v1/workspaces/$PLANE_WS/projects/$PLANE_PROJECT/work-items/" \
    -H "X-Api-Key: $(cat $PLANE_TOKEN_FILE)" -H 'Content-Type: application/json' \
    -d "{\"name\":\"$1\",\"description_html\":\"<p>$3</p>\",\"priority\":\"high\",
         \"state\":\"00f00a6b-ffd6-4ce5-80f2-a88babdda11f\",\"assignees\":[],\"labels\":[],
         \"parent\":\"$2\"}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])'
}

LEDGER=$(mk "[LEDGER] Facts" "$ROOT" "Append-only. One comment per fact. Never edit a fact comment.")
REPORT=$(mk "[REPORT] <study title>" "$ROOT" "Body is the report; ledger comments hold the evidence.")
CHARTER=$(mk "[CHARTER] <question>" "$ROOT" "Assumptions, effort/breadth/budget, accepted bias cost, status.")
```

Then one item per decision and per task, same `mk`, names `[D1] …`, `[T1.1] …`.

**Re-parent existing items** (if the run predates the tree):

```bash
for ID in $(curl -s -H "X-Api-Key: $(cat $PLANE_TOKEN_FILE)" \
   "$PLANE_BASE/api/v1/workspaces/$PLANE_WS/projects/$PLANE_PROJECT/work-items/" \
   | python3 -c 'import json,sys; [print(i["id"]) for i in json.load(sys.stdin)["results"] if i["parent"] is None and not i["name"].startswith("[STUDY]")]'); do
  curl -s -o /dev/null -X PATCH \
    "$PLANE_BASE/api/v1/workspaces/$PLANE_WS/projects/$PLANE_PROJECT/work-items/$ID/" \
    -H "X-Api-Key: $(cat $PLANE_TOKEN_FILE)" -H 'Content-Type: application/json' \
    -d "{\"parent\":\"$ROOT\"}"
done
```

---

## 4. Post the facts

Facts are extracted from the markdown ledger and posted as comments. The extraction handles
both `### F12 Title` and compound `### F1.7/F1.8 Title` headings.

```bash
scripts/post-facts.py \
  --ledger <repo>/LEDGER.md \
  --extra <repo>/WS1.md \
  --extra <repo>/WS2.md \
  --extra <repo>/WS3.md \
  --extra <repo>/WS4.md \
  --ledger-item "$LEDGER" --pace 0.4
```

The script is `scripts/post-facts.py` and is idempotent: it reads existing comments first and only
posts facts whose ID is absent. Re-running after a timeout is safe.

**Fact comment shape** (what the script emits):

```
F12  <the claim, one sentence>
Provenance: primary | secondary | inference | unknown
Support:    corroborated | direct | partial | contradicted | absent | unjudgeable
Sources:    <url> (accessed YYYY-MM-DD)
Why:        <one sentence, tied to D3>
Detail:     <arithmetic, caveats>
```

The legacy `V/R/I/?` grade is kept in the comment as `Grade (legacy):` so nothing is lost
while the two-axis mapping beds in.

---

## 5. Write the report and link the decisions

```bash
scripts/md-to-html.py REPORT.md > /tmp/report.html
curl -s -o /dev/null -w '%{http_code}\n' -X PATCH \
  "$PLANE_BASE/api/v1/workspaces/$PLANE_WS/projects/$PLANE_PROJECT/work-items/$REPORT/" \
  -H "X-Api-Key: $(cat $PLANE_TOKEN_FILE)" -H 'Content-Type: application/json' \
  --data-binary @<(python3 -c 'import json,sys; print(json.dumps({"description_html": open("/tmp/report.html").read()}))')

# Each decision points at the evidence.
for D in $DECISION_IDS; do
  curl -s -o /dev/null -X POST \
    "$PLANE_BASE/api/v1/workspaces/$PLANE_WS/projects/$PLANE_PROJECT/work-items/$D/comments/" \
    -H "X-Api-Key: $(cat $PLANE_TOKEN_FILE)" -H 'Content-Type: application/json' \
    -d '{"comment_html":"<p>Evidence: facts are comments on <code>[LEDGER] Facts</code>.</p>"}'
done
```

---

## 6. Validate before declaring it done

```bash
node scripts/validate-run.js \
  --project "$PLANE_PROJECT" --root "$ROOT" \
  --workspace "$PLANE_WS" --base "$PLANE_BASE" \
  --token-file "$PLANE_TOKEN_FILE"
```

| exit | meaning |
|---|---|
| `0` | one root, scaffolding present, every cited fact on the ledger |
| `1` | defects printed as `DEFECT:` lines — **the run is not deliverable** |
| `2` | usage or connection error |

Checks, in order: root exists and has no parent · exactly one `[CHARTER]`/`[LEDGER]`/`[REPORT]`
· no duplicate fact IDs · **every fact the report cites exists as a comment** · every `[Dk]`
carries a `[LEDGER]` pointer comment · notes if no child is labelled.

The fourth check is the one that catches the failure this runbook exists for: findings in
files, nothing in the tracker.

---

## 7. What the validator caught on the first real run

Recorded because it is evidence the check works, not because the run was clean:

| Defect | Cause |
|---|---|
| `no [CHARTER] item` + `no [Dk] decision items` | items were named `WS1 …`/`D1 …`, not `[WS1]`/`[D1]` — the matcher was too strict, then fixed to accept both |
| `report cites 16 facts with no ledger comment` | WS files use compound IDs (`F1.7/F1.8`); the extractor split on the first ID only |
| `report cites F1.9` | **the report was wrong** — F1.9 never existed; the kappa datum is F1.7. Report corrected rather than a fact fabricated |

---

## 8. Known limits

- **Parent filtering is ignored by Plane v1.** `?parent=null` returned all 186 items in a
  sibling project, children included. The tree is for ownership and lifecycle, **not** for
  de-cluttering a board. This is why facts are comments, not children.
- **No depth guarantee** beyond two levels (root → item). Keep tasks at level 2 and put the
  workstream in the `[T2.1]` prefix.
- **`assignees` replaces the whole set.** A write that omits it is fine; a write that sets it
  unassigns everyone else. `addAssignees` merges; a raw PATCH does not.
- **Duplicate comment posts are not deduplicated** by Plane. The script is idempotent by
  reading first; a manual retry is not.
- **Comment text is not confirmed searchable.** The `[Dk]` → cited IDs → `[LEDGER]` path does
  not depend on it; free-text search of the ledger does.