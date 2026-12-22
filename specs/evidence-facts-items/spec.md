# Spec: facts as ledger items

Feature: FR-119 (frame). Source: the PRD in this folder. Tier 3.

## Requirements

- **FR-120** The writer posts each fact as a child item of its ledger, and the item's title opens with the fact's ID. [NEEDS CLARIFICATION: DEC-002 the spike that checks how the project list shows sub-items runs before the writer ships]
  - check: `test-fact-items-writer.sh`
  - Scenario: a fact is written as an item
    - Given an evidence ledger with no facts
    - When the writer posts fact F9
    - Then the ledger has one child item, and its title opens with F9

- **FR-121** The writer links each fact item, with a relates link, to every issue that the fact's Cites field names.
  - check: `test-fact-items-writer.sh`
  - Scenario: a fact is linked to what it cites
    - Given a fact F9 whose Cites field names issue 4
    - When the writer posts F9
    - Then issue 4 shows one relates link to the item for F9

- **FR-122** A rerun creates no fact item and no link that already exists.
  - check: `test-fact-items-writer.sh`
  - Scenario: a second run changes nothing
    - Given the writer has posted F9 and its link
    - When the writer runs again on the same ledger
    - Then the ledger still has one item for F9, and issue 4 still has one link to it

- **FR-123** The writer refuses a fact whose ID is already on the ledger, as a comment or as an item, and names the ID.
  - check: `test-fact-items-writer.sh`
  - Scenario: a duplicate is refused
    - Given the ledger already holds F9 as a comment
    - When the writer posts F9
    - Then the writer names F9 and creates no item for it

- **FR-124** The validator accepts a fact held as a ledger item when a citation gives the item's key in square brackets after the fact's ID, and the key names that item.
  - check: `test-fact-items.sh`
  - Scenario: a keyed citation passes
    - Given fact F2 is an item under the ledger, with key 4
    - When a report cites F2 with key 4
    - Then the validator accepts the report (exit 0)

- **FR-125** The validator rejects a citation of an item-held fact that has no key, and a key that does not name the item holding that fact.
  - check: `test-fact-items.sh`
  - Scenario: a bare or wrong citation fails
    - Given fact F2 is an item under the ledger, with key 4, and node 9 is another issue
    - When a report cites F2 alone, or F2 with key 9
    - Then the validator names the citation and fails (exit 1)

- **FR-126** A fact held as a ledger comment still validates when cited by its ID alone, and a ledger written before this change validates with the same result.
  - check: `test-files-store.sh`
  - Scenario: a legacy ledger passes unchanged
    - Given a ledger with a fact held as a comment, and a report that cites it by ID
    - When the validator runs
    - Then the result is the same as before the change (exit 0)

- **FR-127** The store daemon creates a child item under a given node, with a title, a body and a column, and returns the new item's key. [NEEDS CLARIFICATION: DEC-003 how the writer creates items]
  - check: `test-store-create-node.sh`
  - Scenario: an item is created under its parent
    - Given a node in the store
    - When a lead asks the store to create an item under that node
    - Then the reply carries the new item's key, and the item's parent is that node

- **FR-128** The store daemon links two nodes with a relates link, and a repeated request for the same link creates no second link.
  - check: `test-store-link-node.sh`
  - Scenario: a link is made once
    - Given two nodes in the store
    - When a lead asks the store to link them twice
    - Then the reply reports the link, and the two nodes share exactly one link

- **FR-129** Only the store daemon reads the tracker key. The writer reads no key, and asks the daemon for each operation.
  - check: `test-cli-no-key.sh`
  - Scenario: the writer holds no key
    - Given no tracker key is in the writer's environment or in its files
    - When the writer posts a fact
    - Then the post succeeds through the daemon, and no key appears in the writer's output

- **FR-130** The writer stops without creating anything when it cannot read the ledger's notes or items completely.
  - check: `test-fact-items-writer.sh`
  - Scenario: an incomplete read creates nothing
    - Given the ledger's listing reports itself incomplete
    - When the writer runs
    - Then it exits with an error that names the incomplete read, and creates no item

- **FR-131** A fact item whose link failed is completed by the next run, and that run creates no second item for the fact.
  - check: `test-fact-items-writer.sh`
  - Scenario: an interrupted write resumes
    - Given the writer created the item for F9 and then failed before linking it
    - When the writer runs again
    - Then F9 has one item, and that item is linked to its cited issue

- **FR-132** A fact item sits in the column whose state is completed. (DEC-004 is open; the recommended option is written here.)
  - check: `test-fact-items-writer.sh`
  - Scenario: a fact is recorded as done
    - Given a fact is posted as an item
    - When the item is read back
    - Then its column is the one whose state is completed

- **FR-133** The writer finds a ledger's existing fact items by reading all of the ledger's children, including those beyond the first page of results.
  - check: `test-itsaplan-list-window.sh`
  - Scenario: a ledger with more children than one page
    - Given a ledger with 1,234 child items
    - When the writer lists them
    - Then all 1,234 come back, and the listing is complete

- **FR-134** The object model reference states that the project list can be filtered to one item's children, and that nothing excludes children from the list.
  - check: human-verified: the owner reads the object model reference and confirms that it states the child filter and the missing exclusion
  - Scenario: the reference matches the platform
    - Given the object model reference
    - When the owner reads its section on the project list
    - Then the section says the child filter exists and that children cannot be excluded

## Non-functional requirements

- **Security:** FR-129 (the tracker key stays in the store daemon).
- **Reliability:** FR-130 (an incomplete read creates nothing) and FR-131 (an interrupted write resumes without a duplicate).
- **Performance efficiency:** FR-133 (complete reads through paging).
- **Maintainability:** FR-134 (the reference matches the platform).
- **Compatibility:** FR-126 (ledgers written before this change validate unchanged).
- **Usability:** not applicable. The writer has no interface that a reader sees; the reader sees the tracker, and DEC-002 covers how the list shows the items.

## Open decisions

- **DEC-001** Which form do fact items take?
  - options: one child item per fact under the ledger, linked to what it affects; a comment per fact on the ledger, with text citations; a row per fact in a ledger document
  - decided: 2026-12-18, by the owner: each fact is a child item of its ledger, linked to the issues its Cites field names, with a relates link (FR-121) (option c for where a fact lives, option d for how it links).
  - owner: the owner
  - affects: FR-120, FR-121
  - disposition: human

- **DEC-002** Does the project list show sub-items acceptably?
  - options: run the spike before the writer ships; ship the writer, then check on the first run
  - owner: the owner
  - affects: FR-120
  - disposition: human
  - recommend: run the spike before the writer ships
  - reason: the list is mostly sub-items already, so a poor list would show only after many runs.

- **DEC-003** How does the writer create items?
  - options: a new store operation through the store daemon; the writer calls the tracker itself with the key; items made by hand
  - owner: the owner
  - affects: FR-127, FR-128, FR-129
  - disposition: human
  - recommend: a new store operation through the store daemon
  - reason: the store daemon already holds the key, so the key stays in one program.

- **DEC-004** Which column does a fact item sit in?
  - options: the completed column; the backlog column
  - owner: the owner
  - affects: FR-132
  - disposition: human
  - recommend: the completed column
  - reason: a fact is established, not pending; a backlog item reads as a task.

- **DEC-005** A fact cites a node that is not an issue. What happens?
  - options: keep the citation as text and say so in the fact; refuse the fact; link through a document
  - owner: the owner
  - affects: FR-121
  - disposition: human
  - recommend: keep the citation as text and say so in the fact
  - reason: links join issues only, so refusing would block real findings.
