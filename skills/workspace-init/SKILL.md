---
name: workspace-init
description: Prepare a git workspace to run the ckstack skills. Checks bun, python3 with PyYAML, the .gitignore entries for node_modules and .ckstack, the pre-commit gate (core.hooksPath), the skill links from scripts/install.sh, the itsaplan contract hash, and the skill frontmatter, then applies the safe local fixes. Use when a clone or worktree is first used with ckstack, or when a skill fails for missing setup. It does not choose a store (store-select does), install dependencies, fetch the contract, create a store folder or read a key.
---

# Workspace init

`<skills>` is the folder that holds the skills: the parent of this skill's base directory (`skills/` inside ckstack). Run commands from the project's root.

Make a git workspace ready for the ckstack skills. The check is read-only. Only `--apply` changes anything, and then only the
two local edits that are safe to repeat. Everything else is printed as a `todo` line with the command to run.

## What each skill needs in the workspace

| Skill | Needs |
|---|---|
| store-select | A store chosen for the session. It asks; it has no default. |
| store-contract, evidence-study, study-review, study-synthesis | The chosen store. For itsaplan: the pinned contract and a key file, named on each call. No skill prints the key. |
| deliver-subagent, deliver-roles | Git worktrees and an integration branch. `node_modules/` in `.gitignore`, or the size gate fails. `bun install --frozen-lockfile` in each worktree. `bun` for `check-boundary.ts`, and `specs/<feature>/`. |
| prd-pipeline, prd-to-spec, spec-to-plan, plan-to-tasks, factory-router | `python3` for `chain.py` and `route.py`, and `specs/<feature>/`. |
| The pre-commit gate (`.githooks/pre-commit`) | `core.hooksPath` set to `.githooks`, `bun`, and the contract at `ITSAPLAN_CONTRACT`. |
| check-skills, check-skill-paths | `python3` with PyYAML. |
| Every skill, as a Claude or agent skill | Links from `scripts/install.sh` into `~/.agents/skills` and `~/.claude/skills`. |

## Steps

1. **Find the repo.** The skill works on the git repo that holds the current folder. Outside git it stops.
2. **Check.** Run `bash <skills>/workspace-init/scripts/init-workspace.sh --check`. It changes nothing. Exit 0 means every
   required item is ok.
3. **Apply the local fixes**, when the user asks for setup: `--apply`. It adds `node_modules/` and `.ckstack/` to
   `.gitignore`, once each, and sets `core.hooksPath` to `.githooks` when the repo has a pre-commit hook. It makes no other change.
4. **Run the todo commands that remain**, after the user confirms each one:
   - `bun install --frozen-lockfile` installs dependencies in this workspace. It is local.
   - `./scripts/install.sh` links the skills into `~/.agents/skills` and `~/.claude/skills`. It writes under the home folder,
     so confirm first.
   Do not install without `--frozen-lockfile`.
5. **Contract.** If the contract is missing, or its sha256 differs from `openapi.lock.json` in the itsaplan folder of `skills/store-contract`,
   tell the owner. The owner fetches it with the owner's key and records the hash in the lock. The fetch script refuses to
   fetch, and this skill never fetches.
6. **Store.** This skill does not choose one. If the session has no store, run `store-select`. A files store folder is
   created only after the user chooses it, with `bun <skills>/store-contract/scripts/study-store.ts --init <folder>`. For
   itsaplan, the key file stays where it is; no skill reads or prints it.
7. **Verify.** Run `--check` again, and `python3 scripts/check-skills.py` and `python3 scripts/check-skill-paths.py`. The
   full suite (`bash scripts/run-all-tests.sh`, about 45 seconds) runs in the pre-commit gate; run it directly when the user
   asks.
8. **Report.** Give the ok, todo and skip lines, and the exit code. Name each remaining todo and who owns it.

## Never

- Fetch the itsaplan contract, or send a request to itsaplan.
- Create a `.ckstack/` folder before the user has chosen the files store.
- Read, print or copy a key file, or put a key on a command line.
- Change a key file's mode. Tell the owner instead.
- Delete a `.gitignore` line, or overwrite a hook.
- Edit `~/.claude` or `~/.agents` by hand. Use `scripts/install.sh`.
- Commit the result. Commit only when the user asks.
- Use `--no-verify` to get past the pre-commit gate.

## Relation to other skills

- `store-select` chooses the store. This skill only reports whether one is set up.
- `store-contract` holds the store rules, the itsaplan contract and the key-file rules.
- Delivery relies on the ignored `node_modules/` and the frozen install in each worktree. Without them its gates fail.
