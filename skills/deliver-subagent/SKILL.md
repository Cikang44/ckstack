---
name: deliver-subagent
description: Carry one request from a plain prompt to a finished, locally merged change, end to end and without per-step steering, with a fresh agent for every task. Slices that share no file can run in parallel, each in its own worktree. Use when a task should run end to end rather than step by step and each task can be briefed on its own; use deliver-roles when the same agents should carry knowledge from slice to slice. A question or a study request is not a task.
---

# deliver-subagent

`<skills>` is the folder that holds the skills: the parent of this skill's base directory (`skills/` inside ckstack). Run commands from the project's root.

Read [delivery-core](../delivery-core/SKILL.md) and follow its procedure. This file adds only how agents are used.

It needs `start`, `wait` and `result` from the [orchestrator contract](../delivery-core/references/orchestrator.md).

## Agents

- **A fresh agent for every task and every retry.** A retried slice goes to a new worker with the failure in its brief.
- Each brief stands alone: the slice, its requirements, the declared files, the oracle command and the final line to
  end with. Assume the agent has read nothing.
- One worker per slice, in its own worktree. Slices with no dependency and no shared hot file may run at the same time.
- At tiers 2 and 3 the oracle writer, the worker and the reviewer of a slice are three different agents.
