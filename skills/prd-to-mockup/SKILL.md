---
name: prd-to-mockup
description: Turn the UI requirements in a locked tier-3 spec into a single-file HTML mockup, one screen per requirement, and record a review that sends gaps back to the requirement. Use after prd-to-spec when spec.md has UI requirements (each carrying a screen attribute), before spec-to-plan. Not for tiers 1 and 2, which have no PRD.
---

# PRD to mockup

`<skills>` is the folder that holds the skills: the parent of this skill's base directory (`skills/` inside ckstack). Run commands from the project's root.

**Ends with:** a mockup in `specs/<feature>/mockup/`, and a recorded review decision for each screen where
one was reviewed. `mockup-check` reports on it; it is advisory and does not gate the next stage.

Only tier 3 has a PRD and a locked spec (F1.9 in the study ledger), so only tier 3 runs this step. A
feature with no UI requirements skips it.

## Inputs

- `specs/<feature>/spec.md`, locked: `chain.py lock` has written `spec.lock`, and `chain.py spec` passes.
- A UI requirement carries an attribute `screen: <name>`, in the same form as `check:`. Requirements
  without it are not screens.
- Sketches the user supplies, if any.

## Outputs

- `specs/<feature>/mockup/index.html`: one file, offline, with one `<section id="FR-NNN">` per screen,
  navigation between screens, and each screen labelled with its FR id.
- `specs/<feature>/mockup/screens.json`: `{"spec_lock_sha256": "...", "screens": {"FR-001": "login"}}`.
  The digest is the SHA-256 of `spec.lock` at build time.
- `specs/<feature>/mockup/review.md`: one line per screen, `- FR-NNN: ok`, `- FR-NNN: change-requirement`
  or `- FR-NNN: reject-screen`, with the reviewer's note. A `change-requirement` line carries the
  proposed requirement text.

## Forward step: write the HTML

1. Read the UI requirements (those with `screen:`), their scenarios and their checks.
2. Write one `<section id="FR-NNN">` per UI requirement, with the requirement's id in its heading.
3. Put nothing on a screen that no requirement states. If a behaviour is needed to make the screen
   work, mark it `data-unspecified` and list it in `review.md`. Do not build it silently.
4. Keep it offline: no external scripts, styles, fonts or images. Inline everything.
5. Write `screens.json` with the digest from `spec.lock`, then run the check.

## Rules

1. One screen per UI requirement. No screen without an FR id.
2. A `change-requirement` finding is never fixed in the HTML alone. The requirement changes through
   spec-evolution, and the mockup is rebuilt from the new lock (F9.6 in the ledger).
3. A mockup built from a different `spec.lock` is stale, and fails the check.
4. Refuse to build from a spec that is not locked or fails `chain.py spec`.

## Check

```bash
python3 <skills>/prd-to-mockup/scripts/mockup_check.py specs/<feature>
```

It fails when a UI requirement has no screen, a section has no screen entry, a screen is not
exactly one section, a screen has no review decision, the page references an external host, or the
digest is stale. `test-mockup-check.sh` seeds each defect and checks that it fails.

## Review and the return step

The reviewer records one decision per screen in `review.md`. A `change-requirement` decision goes to
spec-evolution by hand until the change-count spike (APIPE-391) shows change events at tier 3. The
procedure is in the spec-evolution skill, "Mockup feedback, by hand". The automated return step is
APIPE-397, built only if that spike passes.

## Out of scope

- Visual design quality, component libraries, back-end or real data.
- Tiers 1 and 2, which have no PRD.
- Adopting an outside tool. Candidates are in the study ledger (F9.2 to F9.4), and none has a licence
  and a return path together.

## Install

The skill is found through a symlink in `~/.claude/skills`, as the other skills are (F6.8 in the ledger).
