# Conductor removed (2026-12-22)

The conductor skill was the old workflow. It is removed. This spec is kept as written, as history. Where it names the
conductor, read the successor:

- The run rules (trigger, one run per item, command table, comment convention, who may write) moved to
  `skills/factory-router/SKILL.md`, section "Run rules".
- The lead's routing, return and wait procedure, and the worker's brief moved to
  `skills/store-contract/references/inbox.md`.
- The worker profiles moved to `skills/store-contract/profiles/`, and the routing checks moved to
  `skills/store-contract/scripts/test-inbox-launch.sh`.
- The conductor's boundary rule was removed from `skills/store-contract/scripts/check-boundary.ts`. The other rules remain.

No requirement changed. FR-114 still names the routing behaviour, which the inbox reference now documents.
