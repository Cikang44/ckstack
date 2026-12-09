# ckstack

Source of truth for my agent skills. Each skill is a directory with a `SKILL.md`
(`name`, `description` frontmatter) plus any scripts or references it needs.

```
skills/
  evidence-study/     multi-workstream, evidence-graded research study
  paseo*/             Paseo daemon operations, advisor, committee, handoff, help, plugins
  prd-authoring/      PRD consumed by prd-to-spec
  prd-to-spec/        PRD -> numbered falsifiable requirements
  spec-to-plan/       requirements -> ordered design plan
  review-spec-plan/   spec/plan defect review against 29148
  plan-to-tasks/      plan -> reviewable tasks on the tracker
  spec-evolution/     requirement deltas after tasks exist
  tasks-to-mvp/       task execution through verification and merge
  prd-pipeline/       chain reference + chain.py validator
  review-code/        diff review ordered by measured catch rate
  ship/               framed issue -> merged oracle-verified commit
```

## Install

```sh
./scripts/install.sh
```

Links the repo into the roots agents read:

| Root | Form | Why |
|---|---|---|
| `~/.agents/skills` | one symlink to `skills/` | OMP's canonical source (`agents:user`), scans `<root>/<skill>/SKILL.md` |
| `~/.claude/skills/<name>` | one symlink per skill | Claude Code root, which may also hold skills this repo does not own |

Both are symlinks, so editing here takes effect immediately. Run it again after adding a
skill to get the new Claude link; re-running with no changes is a no-op.

Overrides: `AGENTS_ROOT`, `CLAUDE_ROOT`, `LINK_CLAUDE=0`.

## Verify

```sh
omp skill list            # 17 skills, source agents:user
realpath skill://ship     # -> <repo>/skills/ship
```

A skill that resolves through the symlink is discovered; the wrapper adds nothing the
agent can see.

## Adding a skill

```sh
mkdir -p skills/my-skill && $EDITOR skills/my-skill/SKILL.md
./scripts/install.sh && omp skill list | grep my-skill
```

Frontmatter needs an explicit `name` and `description` — OMP's native provider requires a
description, and without one matching degrades to nothing.

## Notes

- `paseo*/` carry `.paseo-managed-files.json` hashes written by Paseo. Editing one of those
  `SKILL.md` files makes Paseo treat the copy as locally modified; edit them in Paseo, or
  delete the manifest if you are taking ownership here.
- Referenced assets go in the skill directory and are read as `skill://<name>/<path>`.
- Keep the layout flat one level under `skills/`; nested `group/skill/SKILL.md` is not
  discovered.