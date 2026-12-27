# The orchestrator contract

A delivery or study skill starts agents only through these five operations. It names no host in its procedure; the
adapter below says how each operation is done on the host in use.

| Operation | What it must do |
|---|---|
| `start` | Start an agent with a written brief, in its own git worktree when it will change files. Returns a handle |
| `wait` | Block until the agent ends its turn, or until a timeout. A timeout is not a failure |
| `result` | Read the agent's final answer by its handle |
| `send` | Give an agent that has ended a turn a new message, with what it already knows kept |
| `stop` | End an agent that is running |

Before starting anything, read the adapter for your host. A skill that needs an operation the host does not have stops
and names the operation. It does not imitate `send` with a fresh agent, because that agent knows nothing.

A result is what the agent reports, not proof. The lead settles work on its own gate runs.

The contract sets no limit on how many agents run at once; the host's own limits apply.

## Adapter: t3

T3 Code threads. Supports `start`, `wait`, `result`, `send` and `stop`.

| Operation | Tool |
|---|---|
| `start` | `t3_thread_launch`; for a worktree, `workspaceStrategy` `{ type: "worktree", branch: "ad/<feature>/<name>", baseRef: "integration/<feature>", startFromOrigin: false }` and `runtimeMode` `auto-accept-edits` |
| `wait` | `t3_thread_wait` |
| `result` | `t3_thread_read` |
| `send` | `t3_thread_send` |
| `stop` | `t3_thread_interrupt` |

## Adapter: subagent

The host's own subagents. Supports `start`, `wait` and `result`. `send` and `stop` depend on the host: check its tool
list before you rely on either.

| Operation | Claude Code |
|---|---|
| `start` | `Agent`, with `isolation: "worktree"` when it will change files |
| `wait` | the call itself, or the notification of a background agent |
| `result` | the agent's final report |
| `send` | `SendMessage`, when the host lists it |
| `stop` | `TaskStop`, when the host lists it |

At tier 1, with no way to start an agent, do the work in place. At tiers 2 and 3, with no way to start a separate oracle
writer and reviewer, stop.
