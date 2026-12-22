# T3 runtime binding for evidence-study

**Status.** Proposal P1 approved on 2026-12-14 (study APIPE-356). The live test ran on 2026-12-14 with `claudeAgent` / `claude-haiku-5-5`, effort `high`, on a throwaway T3 project. Results are under *Live test*. Facts: APIPE-358, F8 to F11, F18, F24 to F28. The study model default is Haiku 5.5 (owner decision, 2026-12-14).

This page says how a subagent is started and returns its finding on T3, and what the skill cannot enforce there. It follows the shape of `itsaplan-object-model.md`. The return path changed with S-011: a worker returns through the inbox, not its reply (see *Return* below and `SKILL.md`, *Collecting returns*).

## How a subagent runs on T3

| Step | Command | Note |
|---|---|---|
| Check the verb | `t3 thread --help` | An unknown verb prints the parent help and exits 0. Check the verb before use (F2.1, from the retired conductor notes). |
| Start | `t3 thread start --json --provider <instance> --model <slug> <project> -` | The brief is read from stdin (`-`), and it names `access: worker`, the worker's `workerId` and its `taskId`. No `--wait`: it has no timeout (F2.5, from the retired conductor notes), so the lead waits with `inbox_wait`. `--provider` and `--model` must be passed together. A project with no default model exits 1 without them (F11). |
| Return | `inbox_return` through the store daemon's MCP, not the reply | The worker's `text` is its finding, in the findings format. The reply names only a failure, and a worker that cannot reach the daemon records no finding. |
| Exit codes | 1 means failed; 2 means waiting for an answer | As the help states (F2.4, from the retired conductor notes). A schema mismatch exits **0** with status `completed` and no `output` key (F25). The findings are not in `output` now, so the lead accepts a run by its return in the inbox, not by its exit code. |
| Store access | the store daemon's MCP (`store-mcp.ts`), which serves `inbox_return` | The daemon must be reachable from the worker's thread. T3 threads reach itsaplan only through the bridge (F8). Repair the bridge first (P3). |

The schema is `references/findings.schema.json`. The start no longer passes it, because the reply carries no findings, so T3 does not check the return against it (see *What the skill cannot enforce*). It has no `pattern` keyword, because T3 rejects that keyword (F24). The task tag and fact-id forms are checked by `scripts/test-findings-schema.mjs` on its fixtures.

## What the skill cannot enforce on T3

- **Stopping a run.** The CLI has no cancel (F9). A run that overruns can be left to finish, not stopped.
- **Counting calls.** The brief states the budget. The worker reports `calls_used` in its return. The parent cannot check the real count from the CLI (F18, untested).
- **A wait deadline.** The start has no `--wait`, which has no timeout (F2.5, from the retired conductor notes). The lead waits with `inbox_wait`, bounded at 45000 ms a call, and calls it again while a return is pending. The bound does not stop the run: a worker that overruns keeps running.
- **The findings schema on return.** Nothing checks the return against `findings.schema.json` when it is written.

The budget on T3 is therefore a stated number, not an enforced one. Say so in every charter that uses T3.

## Model

**Default for study workers: `claude-haiku-5-5`**, with `--provider claudeAgent` and `--option effort=high`, as set by the owner on 2026-12-14. The value lives in configuration, and it is the one the live test used. No Opus (DF21, APIPE-219). A different model is a config change and needs a new live test.

## Live test (run 2026-12-14)

1. **Schema met** (F26): exit 0, status `completed`, `output` present. The output passes the schema and the form checks. The worker reported `calls_used` as 3.
2. **Schema not met** (F25): the schema asked for five findings where the brief had one fact. The worker refused to pad and reported the rejection in its reply. Exit 0, status `completed`, **no `output` key**.
3. **Bridge reach** (F27): a read-only thread called `get_project` on APIPE through the bridge and reported 5 columns, matching the state after the column deletion.

The `pattern` keyword is rejected by T3 (F24): a schema that contains it fails with exit 1 and "The output schema is not a usable JSON Schema."

## Not verified

- Whether a worker's `calls_used` matches its real tool calls (F18; the worker's own count was not checked against a trace).
- A schema-mismatch run that exits non-zero: none was seen. The exit-code mapping for schema failures is 0, as recorded.
- Multiple concurrent threads on one project were run only twice, and no load behaviour was measured.
- A start without `--wait`, and the `inbox_return` call from a T3 thread, have not run live. The round trip is tested with `inbox.ts` and the daemon (`scripts/test-inbox-evidence.sh`).
