#!/usr/bin/env bash
# FR-120 to FR-133: the fact-item writer (skills/evidence-study/scripts/fact-items.js) against an in-memory fake of the four
# itsaplan store methods it uses. The fake fails any call the scenario does not allow, so a write a scenario forbids (an item
# for a refused fact, a second item after a failed link) fails the case. Exits 0 only if every case passes.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

cat > "$work/writer.mjs" <<'JS'
// argv: <repo root>
import path from "node:path";
import { pathToFileURL } from "node:url";

const [repo] = process.argv.slice(2);
let postFactItems;
try {
  ({ postFactItems } = await import(pathToFileURL(path.join(repo, "skills/evidence-study/scripts/fact-items.js")).href));
} catch (error) {
  console.log(`FAIL fact-items.js does not load: ${error.message}`);
  process.exit(1);
}

let failures = 0;
const assert = (ok, message) => {
  if (!ok) throw new Error(message);
};
async function run(label, body) {
  try {
    await body();
    console.log(`ok   ${label}`);
  } catch (error) {
    failures += 1;
    console.log(`FAIL ${label}: ${error.message}`);
  }
}
const rejects = async (promise) => {
  try {
    await promise;
  } catch (error) {
    return error;
  }
  throw new Error("the run returned, but it should have stopped");
};

const READS = ["listNotes", "listNodes"];
const WRITES = [...READS, "createChildNode", "linkNodes"];

// The fake: study S, ledger L under it, and two issues: APIPE-4 (I4) and APIPE-9 (I9). `flags` marks a read incomplete
// (notes, children, all); `failLinks` makes the first N linkNodes calls throw without linking.
function fakeStore({ notes = [], children = [], flags = {}, allow = WRITES, failLinks = 0 } = {}) {
  const calls = [];
  const nodes = new Map();
  const links = [];
  let seq = 0;
  const add = (node) => nodes.set(node.id, { identifier: null, body: "", column: null, parent: null, ...node });
  add({ id: "S", title: "[STUDY] facts" });
  add({ id: "L", title: "[LEDGER] Facts", parent: "S" });
  add({ id: "I4", identifier: "APIPE-4", title: "issue four" });
  add({ id: "I9", identifier: "APIPE-9", title: "issue nine" });
  children.forEach((child, i) => add({ id: `C${i}`, parent: "L", ...child }));
  const guard = (name, args) => {
    calls.push({ name, args });
    if (!allow.includes(name)) throw new Error(`fake store: ${name} is not allowed in this scenario`);
  };
  const asNode = (n) => ({ id: n.id, identifier: n.identifier, title: n.title, parent: n.parent, labels: [], state: null, initiative: null });
  return {
    calls,
    nodes,
    links,
    async listNotes(nodeId) {
      guard("listNotes", { nodeId });
      return { notes: nodeId === "L" ? notes.map((n) => ({ ...n })) : [], complete: flags.notes ?? true };
    },
    async listNodes(filter = {}) {
      guard("listNodes", filter);
      const scoped = "parent" in filter;
      const rows = [...nodes.values()].filter((n) => !scoped || n.parent === filter.parent);
      return { nodes: rows.map(asNode), complete: scoped ? (flags.children ?? true) : (flags.all ?? true) };
    },
    async createChildNode(parent, opts) {
      guard("createChildNode", { parent, opts });
      assert(nodes.has(parent), `createChildNode: ${parent} is not a node`);
      const keys = Object.keys(opts ?? {}).sort().join(",");
      assert(keys === "body,title", `createChildNode got ${keys}: the writer passes only title and body, the store picks the column`);
      const id = `N${++seq}`;
      nodes.set(id, { id, identifier: null, title: opts.title, parent, body: opts.body, column: "completed" });
      return { id };
    },
    async linkNodes(source, target) {
      guard("linkNodes", { source, target });
      const found = links.find((l) => (l.source === source && l.target === target) || (l.source === target && l.target === source));
      if (found) return { linkId: found.id, created: false };
      if (failLinks > 0) {
        failLinks -= 1;
        throw new Error("link_issues failed");
      }
      const link = { id: `R${links.length + 1}`, source, target, kind: "relates" };
      links.push(link);
      return { linkId: link.id, created: true };
    },
  };
}

const fact = (id, cites = [], claim = `the claim of ${id}`) => ({
  id, claim, grade: "V", sources: "example", why: "it holds", affects: "FR-1", detail: "a detail", cites,
});
const under = (s, parent) => [...s.nodes.values()].filter((n) => n.parent === parent);
const linksOf = (s, a, b) => s.links.filter((l) => (l.source === a && l.target === b) || (l.source === b && l.target === a));
const creates = (s) => s.calls.filter((c) => c.name === "createChildNode").length;

await run("FR-120: F9 is one child item of the ledger, and its title opens with F9", async () => {
  const s = fakeStore();
  const r = await postFactItems({ store: s, ledgerId: "L", facts: [fact("F9")] });
  const kids = under(s, "L");
  assert(kids.length === 1, `the ledger has ${kids.length} children, expected 1`);
  assert(/^F9\b/.test(kids[0].title), `the title is "${kids[0].title}", expected it to open with F9`);
  assert(JSON.stringify(r.created) === '["F9"]', `created ${JSON.stringify(r.created)}`);
});

await run("FR-121: the item has one relates link to APIPE-4, the issue F9 cites, and to nothing else", async () => {
  const s = fakeStore();
  await postFactItems({ store: s, ledgerId: "L", facts: [fact("F9", ["APIPE-4"])] });
  const item = under(s, "L")[0];
  const found = linksOf(s, item.id, "I4");
  assert(found.length === 1 && found[0].kind === "relates", `links from the item to APIPE-4: ${found.length}`);
  assert(s.links.length === 1, `the writer made ${s.links.length} links, expected 1`);
});

await run("FR-132: the item is created with title and body only, and sits in the completed column", async () => {
  const s = fakeStore();
  await postFactItems({ store: s, ledgerId: "L", facts: [fact("F9")] });
  const item = under(s, "L")[0];
  assert(item.column === "completed", `the item's column is ${item.column}, expected completed`);
  assert(s.calls.filter((c) => c.name === "createChildNode").length === 1, "createChildNode was not called once");
});

await run("FR-122: a rerun creates no item and no link that already exists", async () => {
  const s = fakeStore();
  const facts = [fact("F9", ["APIPE-4", "APIPE-9"])];
  await postFactItems({ store: s, ledgerId: "L", facts });
  const before = { creates: creates(s), links: s.links.length, items: under(s, "L").length };
  const r = await postFactItems({ store: s, ledgerId: "L", facts });
  assert(creates(s) === before.creates, `the rerun created ${creates(s) - before.creates} item(s)`);
  assert(s.links.length === before.links, `the rerun made ${s.links.length - before.links} link(s)`);
  assert(under(s, "L").length === before.items, "the rerun changed the ledger's children");
  assert(r.created.length === 0 && r.linked.length === 0, `the rerun reported ${JSON.stringify(r)}`);
});

await run("FR-123: a fact the ledger holds as a comment is refused, named, and creates nothing", async () => {
  const s = fakeStore({ notes: [{ id: "n1", body: "**F9** a comment-held fact\n\nGrade: V" }], allow: READS });
  const r = await postFactItems({ store: s, ledgerId: "L", facts: [fact("F9", ["APIPE-4"])] });
  assert(r.refused.length === 1 && r.refused[0].id === "F9", `refused ${JSON.stringify(r.refused)}`);
  assert(r.refused[0].reason.includes("F9"), `the refusal does not name F9: ${r.refused[0].reason}`);
  assert(creates(s) === 0 && s.links.length === 0, "the writer created an item or a link for the refused fact");
});

await run("FR-123: a fact the ledger holds as an item with another title is refused, named, and creates nothing", async () => {
  const s = fakeStore({ children: [{ title: "F9 — an older claim" }], allow: READS });
  const r = await postFactItems({ store: s, ledgerId: "L", facts: [fact("F9", ["APIPE-4"])] });
  assert(r.refused.length === 1 && r.refused[0].id === "F9", `refused ${JSON.stringify(r.refused)}`);
  assert(r.refused[0].reason.includes("F9"), `the refusal does not name F9: ${r.refused[0].reason}`);
  assert(creates(s) === 0 && s.links.length === 0, "the writer created an item or a link for the refused fact");
});

await run("FR-130: incomplete notes stop the run, name the read, and create nothing", async () => {
  const s = fakeStore({ flags: { notes: false }, allow: READS });
  const err = await rejects(postFactItems({ store: s, ledgerId: "L", facts: [fact("F9", ["APIPE-4"])] }));
  assert(/notes/.test(err.message), `the error does not name the notes read: ${err.message}`);
  assert(creates(s) === 0 && s.links.length === 0, "the run created something");
});

await run("FR-130: incomplete children stop the run, name the read, and create nothing", async () => {
  const s = fakeStore({ flags: { children: false }, allow: READS });
  const err = await rejects(postFactItems({ store: s, ledgerId: "L", facts: [fact("F9", ["APIPE-4"])] }));
  assert(/children/.test(err.message), `the error does not name the children read: ${err.message}`);
  assert(creates(s) === 0 && s.links.length === 0, "the run created something");
});

await run("FR-130: an incomplete node list stops the run, names it, and creates nothing", async () => {
  const s = fakeStore({ flags: { all: false }, allow: READS });
  const err = await rejects(postFactItems({ store: s, ledgerId: "L", facts: [fact("F9", ["APIPE-4"])] }));
  assert(/node list/.test(err.message), `the error does not name the node list read: ${err.message}`);
  assert(creates(s) === 0 && s.links.length === 0, "the run created something");
});

await run("FR-131: a run whose link failed is completed by the next run, with no second item", async () => {
  const s = fakeStore({ failLinks: 1 });
  const facts = [fact("F9", ["APIPE-4", "APIPE-9"])];
  const err = await rejects(postFactItems({ store: s, ledgerId: "L", facts }));
  assert(/link_issues failed/.test(err.message), `the first run stopped for another reason: ${err.message}`);
  assert(under(s, "L").length === 1, `after the failed run the ledger has ${under(s, "L").length} children, expected 1`);
  assert(s.links.length === 0, "the failed link was recorded");
  const r = await postFactItems({ store: s, ledgerId: "L", facts });
  assert(under(s, "L").length === 1, `after the next run the ledger has ${under(s, "L").length} children, expected 1`);
  assert(creates(s) === 1, `createChildNode was called ${creates(s)} times across both runs, expected 1`);
  const item = under(s, "L")[0];
  assert(linksOf(s, item.id, "I4").length === 1 && linksOf(s, item.id, "I9").length === 1, "the item is not linked to both cited issues");
  assert(r.created.length === 0 && r.resumed.join() === "F9", `the next run reported ${JSON.stringify(r)}`);
});

await run("FR-133: a ledger with 1,234 children is read whole, and the fact at its end is found, not posted again", async () => {
  const kids = Array.from({ length: 1234 }, (_, i) => ({ title: i === 1233 ? "F1234 — the claim" : `[S${i}] a spike` }));
  const s = fakeStore({ children: kids, allow: READS });
  const r = await postFactItems({ store: s, ledgerId: "L", facts: [fact("F1234", [], "the claim")] });
  assert(s.calls.some((c) => c.name === "listNodes" && c.args.parent === "L"), "the children were not listed with the parent filter");
  assert(r.resumed.join() === "F1234" && r.created.length === 0, `reported ${JSON.stringify(r)}`);
});

await run("a fact whose Cites names no item in the store is refused, named, and creates nothing", async () => {
  const s = fakeStore({ allow: READS });
  const r = await postFactItems({ store: s, ledgerId: "L", facts: [fact("F9", ["APIPE-999"])] });
  assert(r.refused.length === 1 && r.refused[0].id === "F9", `refused ${JSON.stringify(r.refused)}`);
  assert(r.refused[0].reason.includes("APIPE-999"), `the refusal does not name APIPE-999: ${r.refused[0].reason}`);
  assert(creates(s) === 0, "the writer created an item for the refused fact");
});

await run("two facts with one ID in the input stop the run before any read or write", async () => {
  const s = fakeStore({ allow: [] });
  const err = await rejects(postFactItems({ store: s, ledgerId: "L", facts: [fact("F9"), fact("F9")] }));
  assert(err.message.includes("F9"), `the error does not name F9: ${err.message}`);
  assert(s.calls.length === 0, `the writer made ${s.calls.length} store call(s)`);
});

console.log(failures === 0 ? "all cases pass" : `${failures} case(s) failed`);
process.exit(failures === 0 ? 0 : 1);
JS

bun "$work/writer.mjs" "$repo"
