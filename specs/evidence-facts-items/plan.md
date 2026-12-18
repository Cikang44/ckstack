# Plan: facts as ledger items

## Data shape

A fact item is a child item of its study's ledger. Its title is the fact ID and claim (`F9 — claim`). Its description is the fact's body: grade, sources, quote, why, affects, detail, and a `Cites:` line that lists the issue keys the fact cites. Its column is the completed column (DEC-004, recommended option). For each cited issue, the fact item has one relates link to that issue. Fact IDs stay unique across the comments and items of one ledger.

## Interfaces

- The store gains two operations at lead access. Create an item under a node, given its title, body and column state; it returns the new item's key. Link two nodes with a relates kind; a repeated link reports that it exists and creates nothing.
- The itsaplan adapter implements both with the tracker's create and link operations. Before creating a link, it reads the source item's links, so a repeat is a no-op.
- The writer is a module with an injected store. The command-line tool supplies the daemon-backed store. The writer lists the ledger's children with the child filter, which pages, so a ledger with more than 500 items is read whole.
- The item path is opt-in (`--as-items`). The comment path stays the default, and its output does not change.

## Deliberately not doing

- Migrating existing comment facts, superseding fact items, hiding sub-items from the project list, and changing how the platform draws links: all are outside the spec's scope.
- The files store cannot link nodes. Item mode refuses a files store with a message that names the cause.
- Non-issue citations stay text (DEC-005, recommended option), and the fact's detail says so.

## Order

The validator step is independent, and it is already written on this branch. The two store-operation steps edit the same tool table and the same adapter, so they run in sequence. The writer step needs the operation names from both. The command-line step wires the tool to the writer and the daemon. The documentation step comes last, so it describes what shipped.

## Rollback

Each step is one commit, reverted in reverse order. The two daemon operations are additive: no existing caller uses them. The validator change is compatible with the comment form (FR-126). The writer is opt-in, so reverting S-004 and S-005 leaves comment posting as it was.

## Repair outside the steps

The check-study test expectation was changed before this plan, so the suite passes with the daemon running. That is a test repair, committed on its own, and it names no requirement.

## Steps

- **S-001** The validator accepts a keyed citation of an item-held fact, and refuses a bare or wrong one.
  - satisfies: FR-124, FR-125, FR-126
  - files: skills/evidence-study/scripts/validate-run.js, skills/evidence-study/scripts/test-fact-items.sh
  - check: `bash skills/evidence-study/scripts/test-fact-items.sh && bash skills/evidence-study/scripts/test-files-store.sh`
  - size: 160 lines

- **S-002** The store can create an item under a node, with a title, body and column, and returns its key.
  - satisfies: FR-127
  - files: skills/store-contract/scripts/store-tools.ts, skills/store-contract/itsaplan/adapter.ts, skills/store-contract/references/store-contract.md, skills/store-contract/scripts/test-store-create-node.sh
  - check: `bash skills/store-contract/scripts/test-store-create-node.sh`
  - size: 180 lines

- **S-003** The store links two nodes with a relates link, and a repeated link creates nothing. Runs after S-002.
  - satisfies: FR-128
  - files: skills/store-contract/scripts/store-tools.ts, skills/store-contract/itsaplan/adapter.ts, skills/store-contract/references/store-contract.md, skills/store-contract/scripts/test-store-link-node.sh
  - check: `bash skills/store-contract/scripts/test-store-link-node.sh`
  - size: 150 lines

- **S-004** The writer creates one child item per fact, links it to each cited issue, skips what exists, refuses a duplicate fact ID, stops on an incomplete read, and finishes an interrupted write without a second item.
  - satisfies: FR-120, FR-121, FR-122, FR-123, FR-130, FR-131, FR-132, FR-133
  - files: skills/evidence-study/scripts/fact-items.js, skills/evidence-study/scripts/test-fact-items-writer.sh
  - check: `bash skills/evidence-study/scripts/test-fact-items-writer.sh && bash skills/store-contract/scripts/test-itsaplan-list-window.sh`
  - size: 260 lines

- **S-005** The command-line tool posts items with `--as-items` through the store daemon, and reads no tracker key.
  - satisfies: FR-129
  - files: skills/evidence-study/scripts/post-facts.js, skills/store-contract/scripts/test-cli-no-key.sh
  - check: `bash skills/store-contract/scripts/test-cli-no-key.sh`
  - size: 120 lines

- **S-006** The evidence-study docs describe the item form, and the object model states the child filter and that children cannot be excluded.
  - satisfies: FR-134
  - files: skills/evidence-study/references/itsaplan-object-model.md, skills/evidence-study/references/runbook.md, skills/evidence-study/SKILL.md
  - check: human-verified: the owner reads the object model's section on the project list and confirms that it states the child filter and that children cannot be excluded.
  - size: 120 lines
