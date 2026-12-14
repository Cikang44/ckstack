# Effort and breadth levels

Moved from `SKILL.md` (proposal P6, study APIPE-356). `SKILL.md` keeps the three controls and the rule for choosing between two rows. The tables below give the shape of each level. The bias cost of each level is in `protocol-notes.md`.

## Effort

| effort | calls | workstreams | subagents | phases that run |
|---|---|---|---|---|
| `quick` | ~12 | 1–2 | 0 | triage → grade → synthesise. No ledger items for facts no decision cites. |
| `standard` | ~20 | 3–4 | 3–5 | all five phases |
| `deep` | ~35 | 4–6 | 5–8 | + adversarial pass (§Phase 5) + instrument re-verify |
| `exhaustive` | unbounded | by decision | waves | + revisit the split, `falsifiers` per fact, two independent screeners |

## Breadth

| breadth | workstreams | depth each | use when |
|---|---|---|---|
| `focused` | 2 | ×2 calls | one option is already chosen; verify it |
| `balanced` | 4 | ×1 | the default |
| `wide` | 6–8 | ×0.5 | surveying a landscape under time pressure |
