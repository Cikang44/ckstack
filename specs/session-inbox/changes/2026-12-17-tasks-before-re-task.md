# Tasks: a shared store server and a session inbox

Source: `specs/session-inbox/plan.md` (S-001 to S-010). Each task is one worktree and one branch, and one writer at a time: run them in the order listed. A task whose check fails stops and reports; the next task does not start. Each task's tracker sub-issue carries the invariants that apply to every task.

- **T-001** Files-store writes wait for the folder lock, bounded at 30 seconds, and the open-time index rebuild runs under the same lock with a busy timeout. Adds the writer-queue and open-under-write tests.
  - step: S-001
  - files: skills/store-contract/files/adapter.ts, skills/store-contract/scripts/test-store-writer-queue.sh, skills/store-contract/scripts/test-store-open-under-write.sh
  - check: `bash skills/store-contract/scripts/test-store-writer-queue.sh && bash skills/store-contract/scripts/test-store-open-under-write.sh && bun skills/store-contract/scripts/study-store.ts --self-test`

- **T-002** A file written by a write that then reports failure is removed. Adds the failed-write test.
  - step: S-002
  - files: skills/store-contract/files/adapter.ts, skills/store-contract/scripts/test-store-failed-write.sh
  - check: `bash skills/store-contract/scripts/test-store-failed-write.sh`

- **T-003** The store tool table and its dispatch move to a shared module, with no change in behaviour.
  - step: S-003
  - files: skills/store-contract/scripts/store-tools.ts, skills/store-contract/scripts/store-mcp.ts
  - check: `bun skills/store-contract/scripts/study-store.ts --self-test`

- **T-004** A loopback store daemon serves the store tools, refuses any non-loopback address, and refuses any request without the owner's token. Adds the access test.
  - step: S-004
  - files: skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-server-access.sh
  - check: `bash skills/store-contract/scripts/test-server-access.sh`

- **T-005** The stdio store server becomes a shim that forwards every call to the daemon and opens no store itself. Adds the two-writer test.
  - step: S-005
  - files: skills/store-contract/scripts/store-mcp.ts, skills/store-contract/scripts/test-store-concurrency.sh
  - check: `bash skills/store-contract/scripts/test-store-concurrency.sh`

- **T-006** The daemon takes each itsaplan project's key from its own config and ignores key paths that callers send. Adds the custody test.
  - step: S-006
  - files: skills/store-contract/scripts/store-tools.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-key-custody.sh
  - check: `bash skills/store-contract/scripts/test-key-custody.sh`

- **T-007** A worker's return is recorded in its lead's inbox and stays there after the worker's session ends. Adds the return command and the return test.
  - step: S-007
  - files: skills/store-contract/scripts/inbox.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-inbox-return.sh
  - check: `bash skills/store-contract/scripts/test-inbox-return.sh`

- **T-008** A repeat of the same return, with the same task state, is recorded once and marked as a repeat. Adds the repeat test.
  - step: S-007
  - files: skills/store-contract/scripts/inbox.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-inbox-repeat.sh
  - check: `bash skills/store-contract/scripts/test-inbox-repeat.sh`

- **T-009** A lead routes each task to a named worker, each worker lists only its own tasks, and the lead's wait ends when every return is in its inbox. Adds the route test.
  - step: S-008
  - files: skills/store-contract/scripts/inbox.ts, skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/test-inbox-route.sh
  - check: `bash skills/store-contract/scripts/test-inbox-route.sh`

- **T-010** Read flags are written atomically under the lock, and the daemon holds no inbox state in memory. Adds the restart test.
  - step: S-009
  - files: skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/inbox.ts, skills/store-contract/scripts/test-inbox-restart.sh
  - check: `bash skills/store-contract/scripts/test-inbox-restart.sh`

- **T-011** A session that declares the worker role cannot write a note or document to a study store. Adds the refusal test.
  - step: S-010
  - files: skills/store-contract/scripts/store-daemon.ts, skills/store-contract/scripts/store-mcp.ts, skills/store-contract/scripts/test-store-worker-refused.sh
  - check: `bash skills/store-contract/scripts/test-store-worker-refused.sh`
