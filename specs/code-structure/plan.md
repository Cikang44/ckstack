# Plan: code structure of the ckstack study tooling

Source: specs/code-structure/spec.md (FR-001 to FR-014). Decided by the owner on 2026-12-13: DEC-001 TypeScript, DEC-002 Bun, DEC-003 generated from the itsaplan OpenAPI contract, DEC-004 Drizzle with bun:sqlite and raw FTS5, DEC-006 replace the one-time checks and keep the rest. Open: DEC-007 (suite time target), which blocks FR-013 only.

## Design

**Data shape.** No on-disk format change. The files store's Markdown files and the derived index keep their current tables (entries, labels, the FTS5 trigram table) and the current SCHEMA version. Drizzle models the entries and labels tables only; the FTS5 table and its MATCH queries stay raw SQL through the sql template, because Drizzle has no virtual-table support.

**Interfaces.** The store's public operations are unchanged. The itsaplan client is generated from a pinned copy of the contract (v1.15.0), restricted to the operations the adapter calls. New shared module for study-root rules (S-002), converted to TypeScript later. New runner: one command that runs every oracle.

**Language.** The store-contract modules become .ts (S-010 to S-015). Each rename updates every reference to the file in the same step: oracles, SKILL.md files, the contract reference and the evidence-study scripts that import the store facade. Commands in the docs change from `node` to `bun`.

**Order.** Fixtures and tests first (S-001, S-003, S-004), so each later change is measured against behaviour recorded before it. Then the shared module (S-002), the test cleanup (S-005), the runtime (S-006), the index change (S-007, S-008). Then the TypeScript conversion, leaves first (S-009 to S-016), and the frontmatter gate last (S-017).

**Not doing.** No HTTP service of our own. No change to itsaplan. No change to the store contract's operations or invariants. No full copy of the 1.4 MB contract in the repo: the pinned copy is fetched with the key and checked by hash.

**Rollback.** Each step is one commit and can be reverted alone. The index is derived: deleting it and reopening the store rebuilds it from the Markdown.

**Risks outside the repo.** The MCP host configuration (not in the repo) starts the store with `node`. S-006 and S-013 change the repo's invocations only; the host configuration must be changed by hand, and this plan does not cover it.

**Blocked.** FR-013 needs DEC-007. No step covers it yet.

## Steps

- **S-001** Record the pre-change store and its expected results, with a backcompat check.
  - satisfies: FR-008
  - files: scripts/fixtures/store-pre-migration/, scripts/fixtures/store-pre-migration.expected.json, scripts/test-store-backcompat.sh
  - check: `bash scripts/test-store-backcompat.sh`

- **S-002** Move the study-root rules into one module that the checker and the index generator both import. Behaviour and exit codes do not change.
  - satisfies: FR-007, FR-010, FR-012
  - files: skills/store-contract/scripts/study-rules.js, skills/store-contract/scripts/check-study.js, skills/store-contract/scripts/build-index.js
  - check: `bash scripts/test-check-study.sh && bash scripts/test-build-index.sh`

- **S-003** Add a test that the API key's contents never reach standard output or standard error, using a sentinel key and an unreachable store.
  - satisfies: FR-011
  - files: scripts/test-key-not-printed.sh
  - check: `bash scripts/test-key-not-printed.sh`

- **S-004** Add one command that runs every oracle, a test that it fails when one fails, a recorded count of passing cases that later steps may not lower, and a recorded time baseline (54.65 s on the tree before the change) with a check against 1.5 times that baseline.
  - satisfies: FR-001, FR-004, FR-005, FR-013
  - files: scripts/run-all-tests.sh, scripts/test-runner.sh, scripts/test-oracle-count.sh, scripts/oracle-baseline.txt, scripts/test-suite-time.sh, scripts/suite-time-baseline.txt
  - check: `bash scripts/test-runner.sh && bash scripts/test-oracle-count.sh && bash scripts/test-suite-time.sh`

- **S-005** Add one standing check for retired paths and the store-contract layout, with the store-move link check and the self-test call folded in. Delete the four one-time checks it replaces. test-solution-split.sh stays (owner confirmed): its 250-line ceiling has no standing replacement, and FR-006 does not allow removal yet.
  - satisfies: FR-005, FR-006
  - files: scripts/test-retired-paths.sh, scripts/test-solution-docs.sh, scripts/test-store-details-moved.sh, scripts/test-store-home.sh, scripts/test-store-move.sh
  - check: `bash scripts/test-retired-paths.sh && bash scripts/test-oracle-count.sh`

- **S-006** Change every `node` invocation in the oracles to `bun`, and add a test that none remains and that the suite passes under Bun.
  - satisfies: FR-001, FR-003
  - files: scripts/test-build-index.sh, scripts/test-check-boundary.sh, scripts/test-check-conductor.sh, scripts/test-check-deliver.sh, scripts/test-check-review.sh, scripts/test-check-study.sh, scripts/test-default-folder.sh, scripts/test-explicit-store.sh, scripts/test-mcp-store-arg.sh, scripts/test-solution-split.sh, scripts/test-store-mcp.sh, scripts/test-study-gate.sh, scripts/test-vocabulary-check.sh, scripts/test-vocabulary-contract.sh, skills/evidence-study/scripts/test-files-store.sh, scripts/test-runtime.sh
  - check: `bash scripts/test-runtime.sh`

- **S-007** Add the Drizzle dependency and the schema for the entries and labels tables, in TypeScript, with the FTS5 table kept as its existing DDL. The adapter does not change yet. A rebuild test records the current query results.
  - satisfies: FR-009
  - files: package.json, bun.lock, skills/store-contract/files/schema.ts, scripts/test-index-rebuild.sh
  - check: `bash scripts/test-index-rebuild.sh`

- **S-008** Switch the files adapter's entries and labels queries to Drizzle, keeping the FTS5 queries as raw SQL. The on-disk format and SCHEMA version do not change.
  - satisfies: FR-008, FR-009
  - files: skills/store-contract/files/adapter.js, skills/store-contract/files/schema.ts
  - check: `bash scripts/test-index-rebuild.sh && bash scripts/test-store-backcompat.sh && bash skills/evidence-study/scripts/test-files-store.sh`

- **S-009** Add the TypeScript configuration and the type-gate test. The test seeds a temporary project with a call that omits a required field, and asserts the compiler fails and names the field.
  - satisfies: FR-002
  - files: tsconfig.json, package.json, bun.lock, scripts/test-type-gate.sh
  - check: `bash scripts/test-type-gate.sh`

- **S-010** Convert the leaf modules to TypeScript: common, vocabulary, and study-rules from S-002. Update their importers and every reference that names them.
  - satisfies: FR-002, FR-007
  - files: skills/store-contract/scripts/common.ts, skills/store-contract/scripts/vocabulary.ts, skills/store-contract/scripts/study-rules.ts, skills/store-contract/scripts/check-study.js, skills/store-contract/scripts/build-index.js, skills/store-contract/scripts/check-boundary.js, skills/store-contract/references/store-contract.md, scripts/test-vocabulary-contract.sh
  - check: `bash scripts/test-check-study.sh && bash scripts/test-vocabulary-contract.sh && bunx tsc -p tsconfig.json --noEmit`

- **S-011** Convert the checker, the index generator and the boundary checker to TypeScript. Update every oracle and every SKILL.md that names them, including their `node` commands, which become `bun`.
  - satisfies: FR-002, FR-007
  - files: skills/store-contract/scripts/check-study.ts, skills/store-contract/scripts/build-index.ts, skills/store-contract/scripts/check-boundary.ts, scripts/test-build-index.sh, scripts/test-check-study.sh, scripts/test-check-boundary.sh, scripts/test-check-named.sh, scripts/test-check-named-fr012.sh, scripts/test-check-conductor.sh, scripts/test-check-deliver.sh, scripts/test-check-review.sh, scripts/test-study-gate.sh, scripts/test-vocabulary-check.sh, skills/ck-ship/SKILL.md, skills/ck-deliver/SKILL.md, skills/conductor/SKILL.md, skills/tasks-to-mvp/SKILL.md, skills/evidence-study/SKILL.md, skills/store-contract/SKILL.md, skills/store-contract/references/store-rules.md
  - check: `bash scripts/test-check-study.sh && bash scripts/test-build-index.sh && bash scripts/test-check-boundary.sh && bunx tsc -p tsconfig.json --noEmit`

- **S-012** Convert the files adapter to TypeScript. Update the facade's import of it, and the files README and the contract's layout references.
  - satisfies: FR-002, FR-008
  - files: skills/store-contract/files/adapter.ts, skills/store-contract/files/adapter.js, skills/store-contract/files/README.md, skills/store-contract/scripts/study-store.js
  - check: `bash scripts/test-index-rebuild.sh && bash scripts/test-store-backcompat.sh && bunx tsc -p tsconfig.json --noEmit`

- **S-013** Convert the store facade and the two MCP servers to TypeScript. Update the evidence-study scripts that import the facade, and the oracles that name these files.
  - satisfies: FR-001, FR-002
  - files: skills/store-contract/scripts/study-store.ts, skills/store-contract/scripts/store-mcp.ts, skills/store-contract/scripts/itsaplan-mcp-bridge.ts, skills/evidence-study/scripts/check-review.js, skills/evidence-study/scripts/post-facts.js, skills/evidence-study/scripts/validate-quotes.js, skills/evidence-study/scripts/validate-run.js, scripts/test-store-mcp.sh, scripts/test-mcp-store-arg.sh, scripts/test-default-folder.sh, scripts/test-explicit-store.sh, scripts/test-solution-split.sh, skills/store-contract/itsaplan/README.md
  - check: `bash scripts/test-store-mcp.sh && bash scripts/test-mcp-store-arg.sh && bash scripts/test-solution-split.sh && bunx tsc -p tsconfig.json --noEmit`

- **S-014** Pin the itsaplan contract by version and hash, and generate a typed client for only the operations the adapter calls. The fetch uses the key file and never prints the key. The generated client is reviewed by its generator configuration and its hash, not by line count.
  - satisfies: FR-002
  - files: skills/store-contract/itsaplan/openapi.lock.json, scripts/fetch-itsaplan-openapi.js, skills/store-contract/itsaplan/openapi.config.json, skills/store-contract/itsaplan/client.generated.ts, scripts/test-itsaplan-client.sh
  - check: `bash scripts/test-itsaplan-client.sh`

- **S-015** Convert the itsaplan adapter to TypeScript on the generated client.
  - satisfies: FR-002
  - files: skills/store-contract/itsaplan/adapter.ts, skills/store-contract/itsaplan/adapter.js, skills/store-contract/scripts/study-store.ts
  - check: `bash scripts/test-store-mcp.sh && bunx tsc -p tsconfig.json --noEmit`

- **S-016** Extend the type-gate test to the real store operations, so that a mismatch with the real signature fails the check.
  - satisfies: FR-001, FR-002
  - files: scripts/test-type-gate.sh, tsconfig.json
  - check: `bash scripts/test-type-gate.sh && bunx tsc -p tsconfig.json --noEmit && bash scripts/run-all-tests.sh`

- **S-017** Confirm which skill-validator copy is live, then close the frontmatter rule gaps in the checker: the 64-character name limit, the 1024-character description limit, the angle-bracket rule, the 500-character compatibility limit and string types. Keep the documented-exceptions file.
  - satisfies: FR-014
  - files: scripts/check-skills.py, scripts/test-check-skills.sh, scripts/skill-frontmatter-exceptions.json
  - check: `bash scripts/test-check-skills.sh`

## Open question for the owner

1. DEC-007: what is the target time for the full suite? The current loop takes about 55 s on this machine. Options: a fixed number of seconds, or a ratio to the measured baseline. FR-013 stays blocked until you answer.
