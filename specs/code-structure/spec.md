# Spec: code structure of the ckstack study tooling

Source: APIPE initiative 2, "Clean the code structure of the ckstack study tooling" (tier 3). Intent lives in the initiative's PRD; this file holds only what must be true. Design belongs in plan.md.

## Requirements

- **FR-001** The store tooling behaves as before. Every existing oracle case passes with its expected output unchanged.
  - check: `for t in scripts/test-*.sh; do bash "$t" >/dev/null || exit 1; done`
  - Scenario: behaviour preserved
    - Given the oracle suite passes at the commit before the change
    - When the same suite runs after the change
    - Then every oracle case reports ok and no expected output differs

- **FR-002** A mismatch between a store operation's declared shape and a caller's use is reported by a machine before any test runs.
  - check: `scripts/test-type-gate.sh` (seeded mismatch fixture; to be written)
  - Scenario: a caller passes the wrong shape
    - Given a store operation whose input is declared with a required field
    - When a caller omits that field
    - Then the check fails and names the operation and the missing field

- **FR-003** The store code runs on the runtime chosen in DEC-002, and the full oracle suite passes on it.
  - check: `scripts/test-runtime.sh` (to be written; runs FR-001 on the chosen runtime)
  - Scenario: suite on the chosen runtime
    - Given the store code is installed on the chosen runtime
    - When the oracle suite runs
    - Then every case passes

- **FR-004** One command runs every oracle in the repository and exits non-zero when any case fails.
  - check: `scripts/run-all-tests.sh` (to be written)
  - Scenario: one failing oracle
    - Given one oracle script is changed to exit 1
    - When the single command runs
    - Then it exits non-zero and names the failing script

- **FR-005** No oracle case is deleted or weakened to pass. The number of cases after the change is at least the number before.
  - check: `scripts/test-oracle-count.sh` (to be written; compares against the recorded baseline)
  - Scenario: case count
    - Given the baseline count of oracle cases is recorded
    - When the change is complete
    - Then the count is at least the baseline

- **FR-006** A one-time migration check is removed only after a standing check covers the same assertion.
  - check: human-verified: the owner reads each removed check next to the standing check that replaces it
  - Scenario: removal of a migration check
    - Given a migration check asserts that old paths are gone
    - When it is removed
    - Then a standing check still fails if an old path reappears

- **FR-007** The checker and the index generator apply the same study-root rules to the same store.
  - check: `scripts/test-check-study.sh && scripts/test-build-index.sh`
  - Scenario: a complete study is seen the same way by both
    - Given a store with one study root, its map under the study index, and its index row
    - When the checker runs and the index is generated
    - Then the checker reports no defect and the generated index lists that root with that map

- **FR-008** A store written before the change is read after it, with the same results.
  - check: `scripts/test-store-backcompat.sh` (to be written; uses a store written by the code before the change)
  - Scenario: old store, new code
    - Given a store written by the code before the change
    - When the new code lists its nodes and documents
    - Then the results match the results recorded before the change

- **FR-009** The derived index of the files store is rebuilt from the Markdown files, and query results after a rebuild match those before it.
  - check: `scripts/test-index-rebuild.sh` (to be written)
  - Scenario: index deleted and rebuilt
    - Given a store with an index and a set of search queries
    - When the index file is deleted and the store is reopened
    - Then the same queries return the same results

- **FR-010** The checker writes nothing to the store it reads.
  - check: `scripts/test-check-study.sh`
  - Scenario: read-only check
    - Given a store with source files
    - When the checker runs
    - Then the source files are unchanged afterwards

- **FR-014** Every skill's SKILL.md frontmatter passes the skill validator's rules, except for exceptions documented in the repository.
  - check: `bash scripts/test-check-skills.sh` (to be written; seeds a skill that breaks each rule)
  - Scenario: a skill with an over-long name
    - Given a skill whose name is 65 characters
    - When the frontmatter check runs
    - Then it fails and names the skill and the rule

## Non-functional requirements

- **FR-011** Security: the itsaplan API key is never printed, logged or copied outside its key file.
  - check: human-verified: the owner reads the diff for any output of the key file's contents
  - Scenario: key not echoed
    - Given a store command is run with a key file
    - When it fails with an error
    - Then the error text does not contain the key

- **FR-012** Reliability: every store script exits 0 when the check passes, 1 when a defect is found, and 2 when the store cannot be certified.
  - check: `scripts/test-check-study.sh && scripts/test-build-index.sh`
  - Scenario: unreadable store
    - Given the store directory does not exist
    - When the checker runs
    - Then it exits 2 and prints no stack trace

- **FR-013** Performance efficiency: the full oracle suite finishes within 1.5 times the baseline time recorded on the same machine (DEC-007).
  - check: `scripts/test-suite-time.sh` (to be written; times the single command from FR-004 and compares it with 1.5 times the recorded baseline)
  - Scenario: suite time
    - Given the baseline time of the suite is recorded on this machine
    - When the single command from FR-004 is timed
    - Then the elapsed time is at most 1.5 times the baseline

## Open decisions

- **DEC-001** Which language are the store modules written in?
  - options: TypeScript; JavaScript with checked JSDoc types
  - owner: product owner (jingglang)
  - affects: FR-002
  - disposition: human
  - decided: TypeScript. Accepted by the owner on 2026-12-13. Store-contract modules are renamed to .ts, and every reference to them is updated in the step that renames it.

- **DEC-002** Which runtime runs the store code?
  - options: Bun; Node
  - owner: product owner (jingglang)
  - affects: FR-003
  - disposition: human
  - decided: Bun. Accepted by the owner on 2026-12-13 (study APIPE-283, decision APIPE-299, with DEC-004). Study evidence: F-283-01 to F-283-04.
  - study: APIPE-283
  - cost: 1 day

- **DEC-003** How is the itsaplan client typed?
  - options: generated from the itsaplan OpenAPI contract; hand-written typed client
  - owner: product owner (jingglang)
  - affects: FR-002
  - disposition: human
  - decided: generated from the itsaplan OpenAPI contract, accepted by the owner on 2026-12-13. The contract is It's a Plan API 1.15.0, OpenAPI 3.0.3, served at /api/docs/json and readable only with an API key (x-api-key). It has 446 paths and 594 operations, each with an operationId; its schemas are inline (no named components), so generated types are anonymous. The generator must cover only the operations the adapter calls, and the contract must be pinned by version and hash, not committed in full.

- **DEC-004** Do the files-store index queries keep raw SQL?
  - options: ORM with a raw escape hatch; query builder over raw SQL; keep raw SQL
  - owner: product owner (jingglang)
  - affects: FR-009
  - disposition: human
  - decided: Drizzle with bun:sqlite for the entries and labels tables; the FTS5 trigram table and its MATCH queries stay raw SQL through the sql template. Typed SQL (Kysely) not adopted. Accepted by the owner on 2026-12-13 (study APIPE-284, decision APIPE-300). Study evidence: F-284-01 to F-284-09.
  - study: APIPE-284
  - cost: 2 days

- **DEC-006** Which scripts are replaced, pruned or kept?
  - options: keep all; prune one-time migration checks and add one runner; also replace the skill frontmatter checker with the skill-creator validator
  - owner: product owner (jingglang)
  - affects: FR-004, FR-006
  - disposition: human
  - decided: keep the 43 standing scripts; replace (not prune) the one-time checks with one standing absence check; a plain bash loop is the runner; the frontmatter checker is not decided here and needs its own requirement before it is planned. Accepted by the owner on 2026-12-13 (study APIPE-285, decision APIPE-301). Study evidence: F-285-01 to F-285-09.
  - study: APIPE-285
  - cost: 1 day

- **DEC-007** What is the target run time for the full suite?
  - options: a fixed number of seconds; a ratio to the measured baseline
  - owner: product owner (jingglang)
  - affects: FR-013
  - disposition: human
  - decided: a ratio of 1.5 times the baseline recorded on the same machine. Accepted by the owner on 2026-12-13. The baseline on this machine is 54.65 s, measured on the tree before the change.
