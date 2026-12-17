# PRD: one shared store server, then a session inbox

Status: decided 2026-12-17. The owner took the recommendation on DEC-1 to DEC-4. Measures 1 and 2 stand
as drafted. The requirements are in `specs/session-inbox/spec.md`, awaiting the owner's read.

## Problem

Sessions that share a study write to its store with no coordination. Two writing at once can report a
failed write that actually landed, and a second session can fail to open the store. A lead session also
has no durable way to receive a worker's result: the result sits in the worker's chat reply and is lost
if that session ends.

A reader can restate this without listing features: sessions that share a study can corrupt its record,
and they cannot hand each other results reliably.

## Who has it

The owner, who runs a lead session with worker sessions, and any evidence study run in parallel. The
cost is a study record with a duplicate or a gap, and a rerun to repair it.

## Success measures

1. **Write fidelity under concurrency (checkable at MVP).** Ratio: writes whose reported result matches
   the store, over all writes made while two or more sessions share one store. Baseline: 79 of 82 in a
   stress probe (two sessions, 40 appends each, plus a document write each); three writes were reported
   failed but landed. A second run left one of the two sessions unable to open the store. Bands:
   passable 100%; good 100% with three sessions; excellent 100% with three sessions and no writer
   refused. Observation: the two-session probe before each release.
2. **Return latency.** Median time from a worker's return to the lead reading it. Baseline: not
   measured. Bands: set after the first baseline run. Observation: the inbox's timestamps.
3. **Counter-measure with a floor.** Returns lost, or delivered twice, across a restart. Floor: zero
   lost. A repeat is acceptable only where the lead can recognise it (DEC-2). Observation: a restart
   test during a run.

## Non-goals

- **Excluded:** a server reachable from another machine.
  **Reason:** one owner on one machine is the MVP; a network listener adds an access surface nobody has
  asked for. **Would return if:** a second machine must write the same study.
- **Excluded:** the agent loop, in which a lead re-dispatches workers unaided.
  **Reason:** the single writer and the inbox must prove durable first. **Would return if:** measures 1
  and 2 pass.
- **Excluded:** reuse of the reference project's code.
  **Reason:** its licence is named "Other", and adopting its design needs no reuse. **Would return if:**
  the owner clears a licence review.

## Tier and paths

Tier **3** (staged), decided. The server holds the tracker key and decides which sessions may write,
which counts as auth. It also changes how every session reaches the store. Paths: the store-contract
skill, the evidence-study skill's validators and fact writer, and the conductor skill.

## Invariants

- One writer per study at a time. Workers hand results to the inbox; the lead records them.
- A write reported as failed has not landed, so a retry cannot duplicate it.
- The tracker key is held in one process and never printed or returned to a session.
- The shared server accepts only the owner's sessions on this machine.
- A return is recorded once per task state; a repeat is recognised, not appended again.

## Open decisions

**DEC-1. Who holds the tracker key?** Decided 2026-12-17: **(b)**, only the shared server holds it.
Owner: jingglang. Disposition: human. Options: (a) each session holds its own, as today; (b) only the
shared server holds it; (c) a separate process per study holds it. Reason, as recommended: one place to
pace requests against the key's rate limit, and one place to revoke it. The cost is one more process that
must be running.

**DEC-2. May a result be delivered twice after a crash?** Decided 2026-12-17: **(a)**, yes, when the
lead can recognise the repeat. Owner: jingglang. Disposition: human. Options: (a) yes, when the lead can
recognise the repeat; (b) no, a failed delivery is shown to the lead; (c) yes, and the lead is not told.
Reason, as recommended: (b) leaves the lead waiting for a return that will not come, and (c) hides the
loss. The cost of (a) is a recognition step on the lead's side.

**DEC-3. One PRD or two?** Decided 2026-12-17: **(a)**, one PRD, with the shared server shipping first.
Owner: jingglang. Disposition: human. Options: (a) one PRD, with the shared server shipping first; (b)
two PRDs, each with its own owner. Reason, as recommended: the inbox depends on the single writer, so the
two share one first slice and one set of measures.

**DEC-4. Is the reference project's mailbox design checked before the inbox is built?** Decided
2026-12-17: **(b)**, a study of its mailbox code and transactions. Owner: jingglang. Disposition: study.
Cost: about 30 lead tool calls (estimate). Options: (a) build from its README and design notes; (b) study
its mailbox code and transactions; (c) prototype, then measure against measure 3. Reason, as recommended:
its durability claims rest on the README and design notes, and reading the code costs less than a
prototype. Non-blocking.

## First slice

One process that owns a study's store and serialises writes from every session that uses it. It is an MCP
server over Streamable HTTP, on loopback only, so every session reaches the store through the same MCP
interface. Measure 1 checks it. The inbox is the next slice, in the same process.

## Handoff

Constraints for `prd-to-spec`: invariants 1 to 4, each `human-verified`. Blocking decisions: DEC-1, DEC-2
and DEC-3, all now decided. DEC-4 does not block.
