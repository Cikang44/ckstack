# ckstack

Source of truth for my agent skills. Each skill is a directory with a `SKILL.md`
(`name`, `description` frontmatter) plus any scripts or references it needs.

```
skills/
  evidence-study/     multi-workstream, evidence-graded research study
  study-synthesis/    merge finished studies into one decision, no re-search
  study-review/       accept, extend or argue against a finished study
  prd-authoring/      PRD consumed by prd-to-spec
  prd-to-spec/        PRD -> numbered falsifiable requirements
  spec-to-plan/       requirements -> ordered design plan
  review-spec-plan/   spec/plan defect review against 29148
  plan-to-tasks/      plan -> reviewable tasks on the tracker
  spec-evolution/     requirement deltas after tasks exist
  tasks-to-mvp/       task execution through verification and merge
  prd-pipeline/       chain reference + chain.py validator
  review-code/        diff review ordered by measured catch rate
  ck-ship/            framed issue -> merged oracle-verified commit
  deliver-subagent/   prompt -> merged commit, a fresh agent for every task
  deliver-roles/      prompt -> merged commit, one long-lived agent for each role
  delivery-core/      their shared procedure, gates and orchestrator contract (reference)
  factory-router/     reads artefacts, names the next skill
  prd-to-mockup/      locked UI requirements -> single-file HTML mockup
  skill-evolution/    change a skill from counted evidence
  store-contract/     the study store contract and its tools
  store-select/       choose the store for a session
  workspace-init/     prepare a clone or worktree to run the skills
```

## Scope

In scope: office documents and scientific research. Out of scope: design and brand, finance,
life sciences and marketing.

## What ckstack leaves to others

ckstack covers a change from request to a verified, human-merged commit. It does not provide the following; set them
up where they belong.

| Not provided | Belongs to |
|---|---|
| Sandbox and outbound network limits for agents | the agent harness or operating system |
| Secret, code and dependency scanning; release signing | each project's CI and forge |
| Branch protection on the default branch | the forge |
| Deploy, rollback, monitoring and incident response | the project that is deployed |
| Cost ceiling; deployment frequency, recovery time and change failure rate | not built |

## Requirements

- Git, and Git Bash on Windows.
- [Bun](https://bun.sh) 1.1.20 or later, for the store tools. `bun install --frozen-lockfile` at the repo root.
- `python3` with PyYAML, for the gates and the skill checks.

## Tests

```sh
bash scripts/run-all-tests.sh        # JOBS=1 runs one test at a time
git config core.hooksPath .githooks  # once per clone: run the checks before each commit
```

CI runs the same suite on Linux and Windows. The itsaplan client check needs a private contract file
(`ITSAPLAN_CONTRACT`); CI and the hook skip it where the file is absent.

## Install

```sh
./scripts/install.sh --dry-run   # what would change
./scripts/install.sh
```

Links the repo into the roots agents read:

| Root | Form | Why |
|---|---|---|
| `~/.agents/skills` | one symlink to `skills/` | OMP's canonical source (`agents:user`), scans `<root>/<skill>/SKILL.md` |
| `~/.claude/skills/<name>` | one symlink per skill | Claude Code root, which may also hold skills this repo does not own |

Both are symlinks, so editing here takes effect immediately. Run it again after adding or
deleting a skill: adding gets the new Claude link, and deleting gets the stale one pruned.
Pruning only removes links whose target is under this repo's `skills/`, so a dangling link
into some other checkout is reported and left alone.

The links follow whatever branch this checkout has out.

An old copy of a ckstack skill, current or removed, is moved to `skills-backup/<time>/` beside the
root's `skills/` folder and replaced by a link. Skills this repo does not own are not touched; if
`~/.agents/skills` holds one, that folder stays a directory and gets one link per ckstack skill.

Overrides: `AGENTS_ROOT`, `CLAUDE_ROOT`, `LINK_CLAUDE=0`.

### Copies

A copy of `skills/` (a plugin cache, or a skills-CLI copy) does not follow this repo. Its
`chain.py` lookups find the validator in the copy when the host gives each skill's base
directory as `SKILL_BASE`, so the five chain-dependent skills need no environment variable.
Without `SKILL_BASE`, set `CKSTACK_SKILLS` to the copy's `skills/` directory; otherwise the
lookup fails with a message. A copy also goes stale without a warning when this repo changes:
compare it with `diff -r` before relying on it.

## Verify

```sh
omp skill list            # one entry per folder under skills/, source agents:user
realpath skill://ck-ship  # -> <repo>/skills/ck-ship
python3 scripts/check-skills.py  # frontmatter rules; documented exceptions in scripts/skill-frontmatter-exceptions.json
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

- Referenced assets go in the skill directory and are read as `skill://<name>/<path>`.
- Keep the layout flat one level under `skills/`; nested `group/skill/SKILL.md` is not
  discovered.
- Avoid names a host reserves. Claude Code will not load a user skill named `ship`,
  `ship-local` or `steward` where its bundled `/ship` exists, so `ship` is `ck-ship` here.

## Licence

MIT. See [LICENSE](LICENSE).
