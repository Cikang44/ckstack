# Plan: two delivery skills over an orchestrator contract, with no store daemon

Source: `specs/delivery-orchestrator/spec.md`. Requirements are not changed here.

1. **Store tools open the store themselves** (FR-105, FR-106, FR-107, FR-110, FR-150, FR-151). `store-mcp.ts` runs the
   tool table in-process; the CLIs take `--key-file` for itsaplan; the daemon, its bridge, tokens, access rules and the
   inbox are deleted with their tests. The files adapter already locks writes, and the itsaplan adapter already
   deduplicates a retried write.
2. **Shared core** (FR-145, FR-146, FR-149). `skills/delivery-core/` holds the common procedure, the gate scripts, the
   run record and the orchestrator contract with its `t3` and `subagent` adapters.
3. **Two delivery skills** (FR-144, FR-147, FR-148). `deliver-roles` and `deliver-subagent` hold only how agents are
   used. `ck-deliver`, `task-lead` and `task-worker` are deleted and every pointer updated.
4. **Study collection** (FR-152). `evidence-study` takes findings from `result`.
