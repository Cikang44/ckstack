# Legacy: Paseo runtime and Plane v1 tracker

LEGACY. The Paseo runtime and the Plane v1 tracker are being replaced by T3 Code and itsaplan (see SKILL.md). Verified against paseo-plane dedc832 on 2026-12-11; the guidance this replaces was verified at 1979f80, 43 commits behind (F1.1, F5.3).

## Paseo runtime (legacy)

Legacy. Paseo is the retired runtime. The current runtime adapter is T3 Code (SKILL.md, Runtime port table). Every row is as documented at HEAD, not verified live. Paseo citations are `HEAD:skills/paseo/SKILL.md, section <heading>, line N`. Paseo-plane paths are under `/home/cikang/workspace/paseo-plane/`.

| Port operation (SKILL.md) | Paseo verb at HEAD | Status |
|---|---|---|
| start | `create_agent` with `title`, `provider`, `initialPrompt`, optional `workspaceId`; returns `agentId` (HEAD:skills/paseo/SKILL.md, section Agents, line 77) | as documented at HEAD, not verified live |
| ask | No ask verb. Follow-ups use `send_agent_prompt` (section Agents, line 87). The one-turn, read-only `/paseo ask` is a paseo-plane convention (README.md, section Plane-driven prompting, lines 197, 201-203), not a Paseo mode | as documented at HEAD, not verified live |
| run (in a worktree) | `create_workspace` with `isolation: "worktree"` and `mode: "branch-off"` (section Workspaces, line 45), then `create_agent` with that `workspaceId` (section Agents, line 77). CLI form: `paseo run --new-workspace worktree --worktree-mode branch-off` (section CLI semantics, line 143) | as documented at HEAD, not verified live |
| steer | `send_agent_prompt` with `activeTurnBehavior: "steer"` (section Agents, line 87). Steering falls back to interruption when unavailable (line 87). The top-level default is `interrupt`, so set `steer` explicitly | as documented at HEAD, not verified live |
| cancel | `archive_agent` (section Agents, line 93): "Interrupts if running, removes from active list." This is archive, not cancel. README.md, section Operating notes, line 159, records that the SDK exposes `archive()` but not `cancel`, and reports `cancel: "archive-only"` | as documented at HEAD, not verified live |
| wait (with deadline) | No deadline verb. Agent-scoped `notifyOnFinish` defaults to true and reports completion, errors and permission requests; "Finish your turn and wait for that notification instead of polling" (section Waiting, lines 130-131). paseo-plane's `wait_for_finish` timeout "is not a cancel" (README.md, Operating notes, line 158) | as documented at HEAD, not verified live |
| permission | Reported through `notifyOnFinish` (section Waiting, line 130). No verb to answer a request appears in the file | as documented at HEAD, not verified live |
| usage | Not in the file. No usage field or verb is listed at HEAD | as documented at HEAD, not verified live |
| one run per item | Not in the file. Enforced by paseo-plane's Postgres partial unique index, not by Paseo (`migrations/001_init.sql:55-57`, F1.4) | as documented at HEAD, not verified live |

Other Paseo verbs at HEAD with no port operation (legacy):

- `update_agent`: changes `name`, `labels` or `settings` of an existing agent (HEAD:skills/paseo/SKILL.md, section Agents, line 89).
- `list_agents`: filters by `cwd`, `statuses`, `sinceHours`, `includeArchived` (section Agents, line 91).
- `list_profiles`: human-configured launch bundles; read every profile's `notes` before launching (section Agent profiles and provider discovery, line 97).

## Plane v1 tracker (legacy)

Legacy. Plane Community Edition v1 is the retired tracker. The current tracker adapter is itsaplan (SKILL.md, Tracker port table). Citations are to `README.md` (paseo-plane), section Plane edition, unless stated.

- **Silent write keys (F1.13).** The write keys are `state`, `labels` and `assignees`. `state_id`, `label_ids` and `assignee_ids` return 200 and change nothing (lines 179-181). Each trap is said to have a regression test (lines 188-189). Those tests were not read (F1.13).
- **`parent_id` is dropped (F1.5).** A comment's `parent_id` is accepted and discarded, and `/replies/` returns 404 (lines 149-152, 183). So the code heads each comment `[role:<role>][run:<run>][seq:<n>]`, and nothing may be threaded (lines 151-152). The header format is in `src/role-messages.ts:215-236`.
- **State groups and label names are per-deployment config (F1.2, F1.7).** The conductor moves items to running (from backlog or unstarted), reviewing (from started) and done (from started) (F1.7, `src/conductor.ts:1823, 1845-1849, 1900`). The config loader rejects state names (README.md, section Files, line 29). Label names are config (F1.2, `src/config.ts:5`; F1.7, `src/config.ts:286-287`). A label the board lacks is skipped and logged, not fatal (F1.7, `src/effects.ts:128-136`; SKILL.md, invariant C7).
- **Comments are not deduplicated (README.md, section Operating notes, line 144).** Each comment carries `external_id` and `external_source`, and the outbox looks it up before creating. The `?external_id=` filter is ignored server-side, so filtering is client-side (section Plane edition, line 182).

## paseo-plane command names

Legacy. These are the MCP tool names of the retired paseo-plane server (README.md, section Persistence, service, and MCP, lines 290-291). They are not current commands. The five current commands are in SKILL.md, section Commands (lines 50-56, with the legacy names at lines 63-64).

| Legacy tool | SKILL.md command | What it posts to the item |
|---|---|---|
| `plane_ask` | `ask` (line 52) | A reply comment. It posts unless `postReply` is false (F1.3) |
| `plane_research` | `research` (line 53) | The finding as a comment; no worktree, no diff (README.md, lines 292-293) |
| `plane_run` | `run` (line 54) | Comments and state (line 54). The only command that writes code (lines 58-59) |
| `plane_steer` | `steer` (line 55) | A "steering queued" comment (F1.3) |
| `plane_cancel` | `cancel` (line 56) | "A state comment" (line 56). No ledger fact confirms the paseo-plane code path, so this is unverified |

Every command that produces output also records it on the item (README.md, section Driving it from Paseo, lines 264-266). `plane_status` (README.md, line 291) has no SKILL.md command.

## Known defects

Legacy. These defects are in the retired paseo-plane code and guidance. Defects (a) and (b) are fixed in the paseo-plane repo. Defect (c) is the exception: its wrong text is in ckstack, so its fix is a ckstack edit.

1. **The coalesced steer carries the item name (F5.2).** In the `claim.kind === "existing"` branch, `text: event.workItem.name` (`src/conductor.ts:547`) sends the item title to the live worker as guidance. The branch is lines 539-552. F1.4 cites lines 549-550 for the text. The line is 547, as checked. Fix file: `/home/cikang/workspace/paseo-plane/src/conductor.ts`, lines 539-552. Fix when a second `plane_run` appends the requester's text.
2. **AGENTS.md says plane_run is the only writer (F1.3).** The line reads "`plane_run` (the only tool that writes)" (`AGENTS.md:16`). The code has `plane_ask` post its reply unless `postReply` is false, and `plane_steer` post a "steering queued" comment. Fix file: `/home/cikang/workspace/paseo-plane/AGENTS.md`, line 16. Fix when the line names `plane_ask` and `plane_steer` as posting. A prose copy of the same claim sits in the ckstack prd-pipeline "Never" column (`skills/prd-pipeline/SKILL.md:150-156`, F1.3). That copy is outside this fix.
3. **"A second plane_run is a no-op" is wrong (F1.4).** A second `plane_run` on a live item is coalesced into a steer (`src/conductor.ts:539-552`, F5.2), as designed (`test/conductor.test.ts:643`). The promise is in ckstack, not in paseo-plane: `/home/cikang/ckstack/skills/prd-pipeline/SKILL.md:158-160` says "A second `plane_run` on an item with an active run is a no-op, not a second worker." The paseo-plane `PLAN.md:448` no-op is a replayed `event_id`, a different case. Fix file: `/home/cikang/ckstack/skills/prd-pipeline/SKILL.md`, lines 158-160. Fix when the guidance says the request is coalesced into a steer.

## What was retired and why

Legacy. Source: `git -C /home/cikang/ckstack diff --cached --name-status` (F4.3). Six Paseo skill directories are staged for deletion, 12 files in all:

- `skills/paseo/` (SKILL.md, .paseo-managed-files.json)
- `skills/paseo-advisor/`
- `skills/paseo-committee/`
- `skills/paseo-handoff/`
- `skills/paseo-help/`
- `skills/paseo-plugin/`

Why: Paseo is the legacy runtime (SKILL.md, Runtime port table, legacy adapter column). The directories are being deleted; nothing here links to them. No link into a paseo* skill exists under `~/.claude/skills` or `~/.agents/skills` (F4.4). Only `paseo/SKILL.md` was read (HEAD). The other five files were not read, so whether they held other references is unverified (F4.3). The staged `ship` to `land` rename (R100) is not a Paseo deletion and is not in this list.
