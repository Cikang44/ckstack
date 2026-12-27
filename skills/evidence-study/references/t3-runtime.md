# T3 runtime notes for evidence-study

How a study worker is started and read on T3. The operations are the t3 adapter of the
[orchestrator contract](../../delivery-core/references/orchestrator.md).

A worker's findings are its final answer, in the findings format of `SKILL.md`. `references/findings.schema.json`
describes it, and nothing checks an answer against it when it is read.

## What the skill cannot enforce on T3

- **Counting calls.** The brief states the budget and the worker reports `calls_used`. The lead cannot check the count.
- **A call budget.** It is a stated number, not an enforced one. Say so in every charter that uses T3.
- **Keeping a worker off the store.** That a worker does not write to the store is a written rule.

## Model

**Default for study workers: `claude-haiku-5-5`** on `claudeAgent` with effort `high`, as set by the owner on
2026-12-14. A different model is a configuration change.
