# Tasks: a shared store server and a session inbox

Source: `specs/session-inbox/plan.md` (S-001 to S-012). Re-derived on 2026-12-17 after the spec change in `specs/session-inbox/changes/2026-12-17-declared-identity-key-custody.md`. T-006 and T-011 were invalidated by that change; T-012 and T-013 are new. The previous version is kept in `changes/2026-12-17-tasks-before-re-task.md`.

Each task is one worktree and one branch, and one writer at a time: run them in the order listed. A task whose check fails stops and reports; the next task does not start. Each task's tracker sub-issue carries the invariants that apply to every task.

- **T-001** Files-store writes wait for the folder lock, bounded at 30 seconds, without blocking the daemon's event loop. The lock file is created with its pid already in it. The open-time index rebuild runs under the same lock with a busy timeout. Adds the writer-queue and open-under-write tests.
  - step: S-001
  - files: skills/store-contract/files/adapter.ts, skills/store-contract/scripts/test-store-writer-queue.sh, skills/store-contract/scripts/test-store-open-under-write.sh
  - check: `bash skills/store-contract/scripts/test-store-writer-queue.sh && bash skills/store-contract/scripts/test-store-open-under-write.sh && bun skills/store-contract/scripts/study-store.ts --self-test`

- **T-002** A write that fails after its file is written puts back the file's previous bytes, or removes the new file, and removes the index rows it wrote. A test-only fault hook makes a write fail at a chosen point. Adds the failed-write test.
  - step: S-002
  - files: skills/store-contract/files/adapter.ts, skills/store-contract/scripts/test-store-failed-write.sh
  - check: `bash skills/store-contract/scripts/test-store-failed-write.sh`

- **T-003** The store tool table and its dispatch move to a shared module. Each tool entry carries its role and a Valibot input schema, and the JSON Schema for `tools/list` is generated from it, with no change in behaviour for existing calls. The packages `valibot` and `@valibot/to-json-schema` are added. The existing MCP tests run against the moved code.
  - step: S-003
  - files: skills/store-contract/scripts/store-tools.ts, skills/store-contract/scripts/store-mcp.ts, package.json
  - check: `bun skills/store-contract/scripts/study-store.ts --self-test && bash scripts/test-store-mcp.sh && bash scripts/test-mcp-store-arg.sh`

- **T-004** A store daemon serves the stores over MCP on loopback. It checks the peer address, Host, Origin and token on every request, refuses a tool with no role entry, pins the protocol version, handles ping, validates every message and argument with Valibot before anything runs, and queues writes per store with a 30-second bound. It exits naming the port if the port is in use. Adds the access test, which uses a test-only bind option to start the daemon on a non-loopback address.
  - step: S-004
  - files: skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-server-access.sh, skills/store-contract/scripts/test-args-validate.sh
  - check: `bash skills/store-contract/scripts/test-server-access.sh && bash skills/store-contract/scripts/test-args-validate.sh`

- **T-005** The stdio store server forwards every MCP message to the daemon as one POST with the owner's token, after checking each line against the same Valibot schemas, and opens no store itself. Two such servers writing one store report results that match it. The existing MCP tests start a daemon on a temporary home first. Adds the two-writer test.
  - step: S-005
  - files: skills/store-contract/scripts/store-mcp.ts, skills/store-contract/scripts/test-store-concurrency.sh, scripts/test-store-mcp.sh, scripts/test-mcp-store-arg.sh
  - check: `bash skills/store-contract/scripts/test-store-concurrency.sh && bash scripts/test-store-mcp.sh && bash scripts/test-mcp-store-arg.sh`

- **T-006** Key custody moves behind the daemon. The daemon takes each itsaplan project's key and base from its config and refuses a caller's base that differs. It serves the itsaplan tools, and the CLIs and the bridge reach the tracker through it, so no CLI reads the key file. The runbook's key handling is removed. Adds the key-custody test. Owner step outside the repo: the T3 itsaplan registration is changed to point at the daemon.
  - step: S-006
  - files: skills/store-contract/scripts/store-tools.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/itsaplan-mcp-bridge.ts, skills/evidence-study/scripts/post-facts.js, skills/evidence-study/scripts/validate-run.js, skills/store-contract/scripts/check-study.ts, skills/store-contract/scripts/check-boundary.ts, skills/store-contract/scripts/build-index.ts, skills/evidence-study/references/runbook.md, skills/store-contract/scripts/test-key-custody.sh
  - check: `bash skills/store-contract/scripts/test-key-custody.sh`

- **T-007** A worker's return is routed to its lead and recorded in the lead's inbox, and stays there after the worker's session ends. A return names a task routed to the caller. Adds the return test.
  - step: S-007
  - files: skills/store-contract/scripts/inbox.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-inbox-return.sh
  - check: `bash skills/store-contract/scripts/test-inbox-return.sh`

- **T-008** A repeat of the same return, with the same task and taskState, is recorded once and marked as a repeat. Adds the repeat test.
  - step: S-007
  - files: skills/store-contract/scripts/inbox.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-inbox-repeat.sh
  - check: `bash skills/store-contract/scripts/test-inbox-repeat.sh`

- **T-009** A worker's `inbox_tasks` lists only its own tasks. The lead's `inbox_wait` takes a bounded timeout, re-reads the inbox every 500 ms, returns the pending tasks and `next` on timeout, and ends when every routed task has a return. It does not take the write queue. Adds the route test.
  - step: S-008
  - files: skills/store-contract/scripts/inbox.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-inbox-route.sh
  - check: `bash skills/store-contract/scripts/test-inbox-route.sh`

- **T-010** Unread returns survive a restart of the daemon. The daemon holds no inbox state in memory. The read state is set by `inbox_ack` or `inbox.ts read --to` only after the text is saved, under the lock. Adds the restart test.
  - step: S-009
  - files: skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/inbox.ts, skills/store-contract/scripts/test-inbox-restart.sh
  - check: `bash skills/store-contract/scripts/test-inbox-restart.sh`

- **T-011** Note and document writes to a study store by a session declaring the worker role are refused, and the result goes to the lead's inbox. Every write tool has a lead-only entry in the role table, and each denial is tested. The role is declared, not verified (DEC-006). Adds the refusal test.
  - step: S-010
  - files: skills/store-contract/scripts/store-tools.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-store-worker-refused.sh
  - check: `bash skills/store-contract/scripts/test-store-worker-refused.sh`

- **T-012** Evidence-study workers return through the inbox. A worker declares its role and workerId and calls `inbox_return`. The lead waits with a bounded `inbox_wait` and saves each return into its `WS*.md` file with `inbox.ts read --to`, so `post-facts` is unchanged. The in-band return in `SKILL.md` and `t3-runtime.md` is replaced. Adds the round-trip test; the skill text is checked by review.
  - step: S-011
  - files: skills/evidence-study/SKILL.md, skills/evidence-study/references/runbook.md, skills/evidence-study/references/t3-runtime.md, skills/evidence-study/scripts/test-inbox-evidence.sh
  - check: `bash skills/evidence-study/scripts/test-inbox-evidence.sh`

- **T-013** The conductor routes each task with `inbox_route`, and states the worker's role and workerId in its brief. The lead waits with a bounded `inbox_wait` and calls again on `next`. Adds the launch test, which routes, returns and refuses one worker write on a temporary daemon; the conductor text is checked by review.
  - step: S-012
  - files: skills/conductor/SKILL.md, skills/conductor/references/t3-code.md, skills/conductor/scripts/test-inbox-launch.sh
  - check: `bash skills/conductor/scripts/test-inbox-launch.sh`
