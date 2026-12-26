# Delta: a run record per slice, two measures from it, and a wall-time limit

Status: **accepted** by the repository owner on 2026-12-27 (in chat) and merged into `spec.md`. Evidence: ledger `sfm-ledger` in eleuth's files store (F5.1, F5.3, F5.8, F5.9, F5.10,
F5.13, F5.14); report under `sfm-map`.

New capability, so a new feature folder. Nothing is MODIFIED or REMOVED.

Not adopted for now: deployment frequency, recovery time, change fail rate, `claude -p` budget flags (`ck-deliver`
does not run workers that way), OpenTelemetry. Token cost waits on a spike: can T3 Code or the session transcripts
report tokens per thread?

No single process runs a slice: the orchestrator calls `sliceloop.py` once per step. So the record is one line
appended by each call to a node for that slice in the session's store.

## ADDED Requirements

- **FR-140** When given the session's store flags and `--record-node <id>`, each of `sliceloop.py red`, `gates`, `attempt` and `merge` appends one note to that slice's node with the UTC time, the command and its result, including each gate's name and verdict for `gates`; a failed write is reported in the output and leaves the command's verdict unchanged.
  - check: `bash skills/ck-deliver/scripts/test-slice.sh`
  - Scenario: a failed gate run is recorded
    - Given a slice whose size gate fails
    - When `gates` runs with a store and `--record-node`
    - Then one note is appended giving the time and the failed gate
  - Scenario: the store refuses the write
    - Given a slice whose gates pass and a record node that does not exist
    - When `gates` runs
    - Then it exits 0 and its output says the record was not written
  - Scenario: a files store inside the gated tree
    - Given a files store folder inside the repository passed to `--repo`
    - When `gates` runs
    - Then the store's files are neither undeclared files nor counted as changed lines

- **FR-141** `sliceloop.py stop` appends the slice's stop reason to its record node and refuses a reason that is not in the stop-reason table of `ck-deliver`.
  - check: `bash skills/ck-deliver/scripts/test-slice.sh`
  - Scenario: an unknown reason
    - Given a record node
    - When `stop` is called with `--reason gave-up`
    - Then it exits 2 and appends nothing

- **FR-142** A report command prints, from the records in the store and from git, the lead time to merge of each slice (first commit to merge into the default branch) and the share of stopped slices that ended `stopped-gate` or `stopped-budget`, and prints `unknown` for a lead time git cannot show.
  - check: `bash skills/ck-deliver/scripts/test-slice.sh`
  - Scenario: a slice not yet merged
    - Given a slice recorded as `done-local` and not on the default branch
    - When the report runs
    - Then its lead time is `unknown`
  - Scenario: stop shares
    - Given four stopped slices, one `stopped-budget` and one `stopped-gate`
    - When the report runs
    - Then the share is 2 of 4

- **FR-143** When given `--wall-limit <seconds>`, `attempt` tells the orchestrator to stop with `stopped-time` once that long has passed since the slice's first record note; it is checked between attempts and does not interrupt a running one.
  - check: `bash skills/ck-deliver/scripts/test-slice.sh`
  - Scenario: the limit has passed
    - Given a first record note two hours old and `--wall-limit 3600`
    - When `attempt` records a failure with budget left
    - Then it exits 1 and names `stopped-time`

## Open decisions

- **DEC-001** Is there a default wall-time limit?
  - disposition: human
  - owner: repository owner
  - options: no limit unless `--wall-limit` is given; a default of one hour per slice
  - recommend: no limit unless `--wall-limit` is given
  - reason: no run has been timed, so any number would be a guess. Set one once records exist
  - decided: no limit unless `--wall-limit` is given (owner, 2026-12-27)
  - affects: FR-143

- **DEC-002** What is the new stop reason called?
  - disposition: human
  - owner: repository owner
  - options: `stopped-time`; `wall_time_reached`
  - recommend: `stopped-time`
  - reason: it matches the other `stopped-*` reasons. The study wrote `wall_time_reached`, the name evidence studies use
  - decided: `stopped-time` (owner, 2026-12-27)
  - affects: FR-141, FR-143

- **DEC-003** Where are the records kept?
  - disposition: human
  - owner: repository owner
  - options: committed under `specs/<feature>/`; ignored by git; recorded in the store
  - recommend: recorded in the store
  - reason: the owner's choice. Records are shared and kept only as far as the chosen store is; a gitignored files store stays on one machine
  - decided: recorded in the store (owner, 2026-12-27)
  - affects: FR-140, FR-142

## Invalidation and reach

- Invalidates nothing: ADDED only.
- Touches `skills/ck-deliver/scripts/sliceloop.py` and its tests, and `skills/ck-deliver/SKILL.md` (commands, the
  stop-reason table).
- `sliceloop.py` is Python and the store adapters are TypeScript, so it needs a small `bun` helper to write and read.
- The record holds only what the orchestrator runs through these commands. A step it skips leaves no line.
- If accepted, the README row in the `fix-unbuilt-claims` branch that says delivery metrics are "not built" changes.
  A cost ceiling stays not built.
