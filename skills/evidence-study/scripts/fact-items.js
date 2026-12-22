/**
 * Posts the facts of one evidence ledger as child items of the ledger (FR-120 to FR-133).
 *
 * Each fact becomes a child item whose title opens with the fact's ID, in the store's completed column: the writer passes no
 * column, and the store picks it. Each item gets one relates link to every issue its Cites field names.
 *
 * A rerun creates no item and no link that already exists. A run that stopped after it created an item and before it linked
 * the item is completed by the next run, which finds the item by its title and links it, with no second item.
 *
 * The store is an itsaplan store (skills/store-contract/itsaplan/adapter.ts): listNodes(filter) returns { nodes, complete },
 * listNotes(id) returns { notes, complete }, createChildNode(parent, { title, body }) returns { id }, and
 * linkNodes(source, target) returns { linkId, created }. Every read must be complete before the first write (FR-130).
 *
 * A fact is already on the ledger when a ledger note's body opens with its ID (the comment form) or when a child item's title
 * opens with it. A child item whose title is this fact's title is the fact from an earlier run, and is resumed. Any other fact
 * already on the ledger is refused: its ID is named, and nothing is created for it (FR-123).
 */

// An item's title opens with the fact's ID, read as validate-run.js reads it.
const ITEM_TITLE_ID = /^\s*\[?(F\d+(?:\.\d+)?)\]?(?=[\s:—–-]|$)/u;
// A note's body opens with the fact's ID, bolded or not; the ID is a whole token.
const NOTE_BODY_ID = /^\s*(?:\*\*|__)?(F\d+(?:\.\d+)?)(?![\p{L}\p{N}_])/u;
const FACT_ID = /^F\d+(?:\.\d+)?$/;

const text = (value) => String(value ?? "").replace(/\s+/g, " ").trim();
const itemTitle = (fact) => text(`${fact.id} — ${fact.claim}`);

function itemBody(fact) {
  const fields = [
    ["Grade", fact.grade],
    ["Sources", fact.sources],
    ["Why", fact.why],
    ["Affects", fact.affects],
    ["Detail", fact.detail],
    ["Cites", (fact.cites ?? []).join(", ")],
  ];
  return fields
    .filter(([, value]) => text(value) !== "")
    .map(([label, value]) => `${label}: ${String(value).trim()}`)
    .join("\n");
}

/**
 * Writes the facts under one ledger. Returns what this run did:
 *   created: IDs of the facts whose item this run created;
 *   resumed: IDs of the facts whose item an earlier run created, which this run kept;
 *   linked:  { id, cite, linkId } for each relates link this run created;
 *   refused: { id, reason } for each fact this run did not write, with the ID named in the reason.
 * It throws, and writes nothing, when a read is incomplete or the input is malformed. A store error during a write stops the run
 * at that point; the next run completes what is missing.
 */
export async function postFactItems({ store, ledgerId, facts }) {
  if (typeof store?.createChildNode !== "function" || typeof store?.linkNodes !== "function") {
    throw new Error("the fact writer needs an itsaplan store: a files store has no child items or links");
  }
  if (!Array.isArray(facts)) throw new Error("facts must be an array of parsed facts");
  const seen = new Set();
  for (const fact of facts) {
    if (!FACT_ID.test(String(fact?.id ?? ""))) throw new Error(`"${fact?.id}" is not a fact ID: nothing was written`);
    if (seen.has(fact.id)) throw new Error(`${fact.id} appears twice in the facts: nothing was written`);
    seen.add(fact.id);
  }

  const notes = await store.listNotes(ledgerId);
  if (!notes.complete) throw new Error(`the ledger's notes (${ledgerId}) did not read in full: nothing was written`);
  const children = await store.listNodes({ parent: ledgerId });
  if (!children.complete) throw new Error(`the ledger's children (${ledgerId}) did not read in full: nothing was written`);
  const everything = await store.listNodes({});
  if (!everything.complete) throw new Error("the store's node list did not read in full, so Cites cannot be resolved: nothing was written");

  const onLedgerAsComment = new Set();
  for (const note of notes.notes) {
    const m = NOTE_BODY_ID.exec(note.body ?? "");
    if (m) onLedgerAsComment.add(m[1]);
  }
  const itemsById = new Map();
  for (const node of children.nodes) {
    const m = ITEM_TITLE_ID.exec(node.title ?? "");
    if (m) itemsById.set(m[1], [...(itemsById.get(m[1]) ?? []), node]);
  }
  const nodeIdByKey = new Map();
  for (const node of everything.nodes) {
    if (node.identifier) nodeIdByKey.set(node.identifier, node.id);
  }

  const result = { created: [], resumed: [], linked: [], refused: [] };
  const plan = [];
  for (const fact of facts) {
    const refuse = (reason) => result.refused.push({ id: fact.id, reason });
    const items = itemsById.get(fact.id) ?? [];
    const unknownCite = (fact.cites ?? []).find((key) => !nodeIdByKey.has(key));
    if (onLedgerAsComment.has(fact.id)) {
      refuse(`${fact.id} is already on the ledger as a comment: no item was created for it`);
    } else if (items.length > 1) {
      refuse(`${fact.id} is held by ${items.length} items under the ledger: no item was created for it`);
    } else if (items.length === 1 && text(items[0].title) !== itemTitle(fact)) {
      refuse(`${fact.id} is already on the ledger as item ${items[0].identifier ?? items[0].id}, with another title: no item was created for it`);
    } else if (unknownCite !== undefined) {
      refuse(`${fact.id} cites ${unknownCite}, which is not an item in the store: no item was created for it`);
    } else {
      plan.push({
        fact,
        existing: items[0]?.id ?? null,
        cites: (fact.cites ?? []).map((key) => ({ key, nodeId: nodeIdByKey.get(key) })),
      });
    }
  }

  for (const { fact, existing, cites } of plan) {
    let itemId = existing;
    if (itemId === null) {
      // The store puts a child item in its completed column (FR-132), so no column is passed.
      itemId = (await store.createChildNode(ledgerId, { title: itemTitle(fact), body: itemBody(fact) })).id;
      result.created.push(fact.id);
    } else {
      result.resumed.push(fact.id);
    }
    for (const { key, nodeId } of cites) {
      // linkNodes creates nothing when a relates link already joins the two items (FR-122, FR-131).
      const link = await store.linkNodes(itemId, nodeId);
      if (link.created) result.linked.push({ id: fact.id, cite: key, linkId: link.linkId });
    }
  }
  return result;
}
