# Tasks: a shared store server and a session inbox

Source: `specs/session-inbox/plan.md` (S-001 to S-014). Re-derived on 2026-12-17 after the delta in `specs/session-inbox/changes/2026-12-17-author-retries-corrections-controls.md`. T-002, T-006, T-007 and T-008 were invalidated by that delta and by the plan changes it records; T-014 and T-015 are new. Earlier versions are kept in `changes/2026-12-17-tasks-before-re-task.md` and `changes/2026-12-17-tasks-before-second-re-task.md`.

Each task is one worktree and one branch, and one writer at a time: run them in the order listed. A task whose check fails stops and reports; the next task does not start. Each task's tracker sub-issue carries the invariants that apply to every task.

- **T-001** Files-store writes wait for the folder lock, bounded at 30 seconds, without blocking the daemon's event loop. The lock file is created with its pid already in it. The open-time index rebuild runs under the same lock with a busy timeout. Adds the writer-queue and open-under-write tests.
  - step: S-001
  - files: skills/store-contract/files/adapter.ts, skills/store-contract/scripts/test-store-writer-queue.sh, skills/store-contract/scripts/test-store-open-under-write.sh
  - check: `bash skills/store-contract/scripts/test-store-writer-queue.sh && bash skills/store-contract/scripts/test-store-open-under-write.sh && bun skills/store-contract/scripts/study-store.ts --self-test`

- **T-002** A write that fails after its file is written puts back the file's previous bytes, or removes the new file, and removes the index rows it wrote. A tracker write carries a request key in its note body, and a retry looks for that key before it writes again, so a retried tracker write lands once. A test-only fault hook and an injected fetch make a write land and then report failure. Adds the failed-write test for files and tracker.
  - step: S-002
  - files: skills/store-contract/files/adapter.ts, skills/store-contract/itsaplan/adapter.ts, skills/store-contract/scripts/test-store-failed-write.sh
  - check: `bash skills/store-contract/scripts/test-store-failed-write.sh`

- **T-003** The store tool table and its dispatch move to a shared module. Each tool entry carries its access and a Valibot input schema, and the JSON Schema for `tools/list` is generated from it, with no change in behaviour for existing calls. The packages `valibot` and `@valibot/to-json-schema` are added. The existing MCP tests run against the moved code.
  - step: S-003
  - files: skills/store-contract/scripts/store-tools.ts, skills/store-contract/scripts/store-mcp.ts, package.json
  - check: `bun skills/store-contract/scripts/study-store.ts --self-test && bash scripts/test-store-mcp.sh && bash scripts/test-mcp-store-arg.sh`

- **T-004** A store daemon serves the stores over MCP on loopback. It checks the peer address, Host and Origin on every request, and checks the bearer token against the two role tokens (FR-118), refusing a token issued to no role before any tool runs. It refuses a tool with no access entry, pins the protocol version, handles ping, and validates every message and argument with Valibot before anything runs. Re-tasked for the DEC-006 delta: the test presents a token issued to no role.
  - step: S-004
  - files: skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-server-access.sh, skills/store-contract/scripts/test-args-validate.sh
  - check: `bash skills/store-contract/scripts/test-server-access.sh && bash skills/store-contract/scripts/test-args-validate.sh`

- **T-005** The stdio store server forwards every MCP message to the daemon as one POST, with the token of the role its registration names, after checking each line against the same Valibot schemas, and opens no store itself. Two such servers writing one store report results that match it. The existing MCP tests start a daemon on a temporary home first. Adds the two-writer test. Re-tasked for the DEC-006 delta: the token comes from the registration (S-015).
  - step: S-005
  - files: skills/store-contract/scripts/store-mcp.ts, skills/store-contract/scripts/test-store-concurrency.sh, scripts/test-store-mcp.sh, scripts/test-mcp-store-arg.sh
  - check: `bash skills/store-contract/scripts/test-store-concurrency.sh && bash scripts/test-store-mcp.sh && bash scripts/test-mcp-store-arg.sh`

- **T-006** Key custody moves behind the daemon. The daemon takes each itsaplan project's key and base from its config and refuses a caller's base that differs. It holds the agent key for each declared name (DEC-007). The first step checks that agent creation returns a key the daemon can store, using one test agent that is then deleted. The CLIs and the bridge reach the tracker through the daemon, so no CLI reads the key file, and the runbook's key handling is removed. Adds the key-custody test. Owner step outside the repo: the T3 itsaplan registration is changed to point at the daemon.
  - step: S-006
  - files: skills/store-contract/scripts/store-tools.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/itsaplan-mcp-bridge.ts, skills/evidence-study/scripts/post-facts.js, skills/evidence-study/scripts/validate-run.js, skills/store-contract/scripts/check-study.ts, skills/store-contract/scripts/check-boundary.ts, skills/store-contract/scripts/build-index.ts, skills/evidence-study/references/runbook.md, skills/store-contract/scripts/test-key-custody.sh
  - check: `bash skills/store-contract/scripts/test-key-custody.sh`

- **T-007** A lead's route appends a routing note to the task's store node, and creates the worker's itsaplan agent on the name's first route (DEC-007). A worker's return is recorded in the lead's inbox, and stays there after the worker's session ends. A return names a task routed to the caller. Every route names a specialty. A route above the lead's `leadTaskLimit` is queued in Todo, and `inbox_promote` starts it when a slot frees. A held return is recorded with its reason. Adds the return and queue tests.
  - step: S-007
  - files: skills/store-contract/scripts/inbox.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-inbox-return.sh, skills/store-contract/scripts/test-inbox-queue.sh
  - check: `bash skills/store-contract/scripts/test-inbox-return.sh && bash skills/store-contract/scripts/test-inbox-queue.sh`

- **T-008** A return with the same task, taskState and text is recorded once and marked as a repeat. A return with the same task and taskState but different text is recorded as a reply to the first (FR-113). Adds the repeat test.
  - step: S-007
  - files: skills/store-contract/scripts/inbox.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-inbox-repeat.sh
  - check: `bash skills/store-contract/scripts/test-inbox-repeat.sh`

- **T-009** A worker's `inbox_tasks` lists only the task nodes whose latest routing note names it. A store list that reports itself incomplete is an error, not an empty list. The lead's `inbox_wait` takes a bounded timeout, re-reads the inbox every 500 ms, returns the pending tasks, with their hold reasons, and `next` on timeout, and ends when every routed task has a return. It does not take the write queue. A study's inbox folder moves to and from `inbox-archive/` through `archive` and `restore`, and `archive` refuses while a return is unread. Adds the route and archive tests.
  - step: S-008
  - files: skills/store-contract/scripts/inbox.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-inbox-route.sh, skills/store-contract/scripts/test-inbox-archive.sh
  - check: `bash skills/store-contract/scripts/test-inbox-route.sh && bash skills/store-contract/scripts/test-inbox-archive.sh`

- **T-010** Unread returns survive a restart of the daemon. The daemon holds no inbox state in memory. `inbox_ack` sets the read state under the lock, only after the store note that recorded the return exists. `inbox.ts read --to` saves the text and does not acknowledge. Adds the restart test.
  - step: S-009
  - files: skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/inbox.ts, skills/store-contract/scripts/test-inbox-restart.sh
  - check: `bash skills/store-contract/scripts/test-inbox-restart.sh`

- **T-011** Note and document writes to a study store by a call that presents the worker token are refused, and the result goes to the lead's inbox. Every write tool has a lead-only entry in the access table, and each denial is tested, including a worker token with no declared access. A call that presents the lead token is accepted as before (FR-116). Re-tasked for the DEC-006 delta.
  - step: S-010
  - files: skills/store-contract/scripts/store-tools.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-store-worker-refused.sh
  - check: `bash skills/store-contract/scripts/test-store-worker-refused.sh`

- **T-012** Evidence-study workers return through the inbox. A worker declares its access and workerId and calls `inbox_return`. The lead waits with a bounded `inbox_wait`, saves each return into its `WS*.md` file with `inbox.ts read --to`, records it in the store with `post-facts`, and only then acknowledges it with the resulting note id. The in-band return in `SKILL.md` and `t3-runtime.md` is replaced. Adds the round-trip test; the skill text is checked by review.
  - step: S-011
  - files: skills/evidence-study/SKILL.md, skills/evidence-study/references/runbook.md, skills/evidence-study/references/t3-runtime.md, skills/evidence-study/scripts/test-inbox-evidence.sh
  - check: `bash skills/evidence-study/scripts/test-inbox-evidence.sh`

- **T-013** The conductor routes each task with `inbox_route`, which appends the routing note and returns `started` or `queued`. It starts the worker on `started`, and calls `inbox_promote` when a slot frees. It states the worker's access, specialty and workerId in the worker's brief, and loads the specialty's profile from `skills/conductor/profiles/`. The lead waits with a bounded `inbox_wait` and calls again on `next`. Adds the launch test, which routes, returns and refuses one worker write on a temporary daemon; the conductor text is checked by review.
  - step: S-012
  - files: skills/conductor/SKILL.md, skills/conductor/references/t3-code.md, skills/conductor/profiles/engineer.md, skills/conductor/profiles/qa.md, skills/conductor/scripts/test-inbox-launch.sh
  - check: `bash skills/conductor/scripts/test-inbox-launch.sh`

- **T-014** A lead cancels a routed task by moving its column to Canceled, and a cancelled task is listed to no worker and refuses a later return. The owning lead reassigns a task by routing it again, and the second worker's list names the task while a return from the first is refused. A due date on the task node is reported by the wait as overdue once it has passed (FR-117). Adds the controls test.
  - step: S-013
  - files: skills/store-contract/scripts/inbox.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-inbox-controls.sh
  - check: `bash skills/store-contract/scripts/test-inbox-controls.sh`

- **T-015** The daemon runs as a systemd user service, so it starts with the owner's session and restarts after a failure. When the daemon is not reachable, the shim's error names the start command. Unread returns survive the restart (FR-112). Adds the service test.
  - step: S-014
  - files: skills/store-contract/scripts/store-daemon.service, skills/store-contract/scripts/store-mcp.ts, skills/store-contract/scripts/test-daemon-service.sh
  - check: `bash skills/store-contract/scripts/test-daemon-service.sh`


- **T-016** Two tokens, one per role. The daemon writes the lead token and the worker token at start, each in a mode 600 file, keeps `token` equal to the lead token, and reads the presented token's role on each request. The shim takes its token file from `--token-file`. A `rotate` command replaces one role's token. Adds the role-token test.
  - step: S-015
  - files: skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/store-mcp.ts, skills/store-contract/scripts/test-role-tokens.sh
  - check: `bash skills/store-contract/scripts/test-role-tokens.sh`