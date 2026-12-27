---
name: deliver-roles
description: Carry one request from a plain prompt to a finished, locally merged change, end to end and without per-step steering, with one long-lived agent for each role that receives new tasks and corrections as messages. Use when the slices build on each other and the agents should keep what they learned; use deliver-subagent when each task can start fresh or slices should run in parallel. A question or a study request is not a task.
---

# deliver-roles

`<skills>` is the folder that holds the skills: the parent of this skill's base directory (`skills/` inside ckstack). Run commands from the project's root.

Read [delivery-core](../delivery-core/SKILL.md) and follow its procedure. This file adds only how agents are used.

It needs `start`, `wait`, `result` and `send` from the [orchestrator contract](../delivery-core/references/orchestrator.md).
On a host with no `send`, stop before any task and say that `send` is missing.

## Agents

- **One agent for each role, for the whole run:** one implementer, and at tiers 2 and 3 one oracle writer and one
  reviewer. Start each the first time it is needed, and give it every later task with `send`.
- **A role is never merged.** The oracle writer, the implementer and the reviewer of a slice are three different
  agents, because an agent that remembers writing the code cannot check it.
- **Corrections and retries** go to the same agent with `send`, with the failure in the message.
- **Slices run one at a time,** since one implementer does them all. It starts each slice on a new branch from the
  current integration head.
- **A message still names everything that matters:** the slice, its requirements, the declared files, the oracle
  command and the final line to end with. What the agent remembers is a help, not a source.
- **A lost or confused agent** is replaced with `start` and a full brief. Note the replacement on the item.
