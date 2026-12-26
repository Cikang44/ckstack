# Delta: findings become backlog items, and a written trigger for postmortems

Status: **accepted** by the repository owner on 2026-12-27 (in chat) and merged into `spec.md`. Evidence: ledger `sfo-ledger` in eleuth's files store (F4.1-F4.4, F4.11, F4.13, F4.18,
F4.20, F4.21); report under `sfo-map`.

New capability, so a new feature folder. Nothing is MODIFIED or REMOVED. The rollback line in `spec-to-plan` already
exists and stays as it is.

Not adopted for now: monitoring, deploy automation, a monitoring agent, OpenTelemetry.

## ADDED Requirements

- **FR-137** Step 8 of `ck-ship` says that each finding of the monthly sample is written to the store as a node labelled `backlog` that names the sampled change.
  - check: `bash scripts/test-incident-learning.sh`
  - Scenario: a sample finds residual slop
    - Given a monthly sample with one finding
    - When the agent follows step 8
    - Then the store holds a `backlog` node naming the change the finding came from

- **FR-138** `ck-ship` names three triggers for a postmortem and for deciding on monitoring: a project built with ckstack gets real users, a shipped defect reaches them, or a rollback is done by hand.
  - check: `bash scripts/test-incident-learning.sh`
  - Scenario: a rollback by hand
    - Given a project built with ckstack where someone rolled a release back by hand
    - When the agent reads the trigger section
    - Then it asks for a postmortem and asks the owner to decide what will be monitored

- **FR-139** A triggered postmortem is a blameless document in the store giving what happened, the impact, a timeline, the root cause and the actions, with each action also a `backlog` node.
  - check: `bash scripts/test-incident-learning.sh`
  - Scenario: an action comes out of a postmortem
    - Given a postmortem with one action
    - When it is written to the store
    - Then the document has all five parts and the action is a `backlog` node

## Open decisions

- **DEC-001** Who counts as a real user for the first trigger?
  - disposition: human
  - owner: repository owner
  - options: anyone other than the people building it; only people who pay or depend on it
  - recommend: anyone other than the people building it
  - reason: it can be answered without judgement, and a defect reaches them either way
  - decided: anyone other than the people building it (owner, 2026-12-27)
  - affects: FR-138

## Invalidation and reach

- Invalidates nothing: ADDED only.
- Touches `skills/ck-ship/SKILL.md` and a new check script.
- These are instructions to the agent. The check confirms the text is there, not that anyone follows it, and no
  script detects a trigger. ckstack still provides no monitoring.
