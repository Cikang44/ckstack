#!/usr/bin/env bash
# A files store that two people or branches may share: note file names do not collide, each note records its author,
# and a file holding unresolved git conflict markers is refused rather than read.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd)"
. "$here/scripts/lib/testenv.sh"
here="$(abs_dir "$here")"
tmp="$(tmpdir)"
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/sharing.mjs" <<'JS'
import fs from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";

const [repo, tmp] = process.argv.slice(2);
const { filesStore, initFilesStore } = await import(pathToFileURL(path.join(repo, "skills/store-contract/files/adapter.ts")).href);
let failed = 0;
const check = (ok, message) => { if (ok) console.log(`ok ${message}`); else { console.log(`FAIL: ${message}`); failed++; } };
const errorOf = async (fn) => { try { await fn(); return ""; } catch (e) { return e.message; } };

const base = path.join(tmp, "base");
initFilesStore(base);
{
  const s = filesStore({ dir: base });
  await s.createNode({ id: "2", title: "[LEDGER] Facts" });
  await s.createDocument({ id: "5", title: "Plan", text: "one" });
  await s.appendNote("2", "shared start");
  s.close();
}

// Two copies of one store each add a note to the same node: the files must not share a name.
const names = [];
for (const who of ["alice", "bob"]) {
  const copy = path.join(tmp, who);
  fs.cpSync(base, copy, { recursive: true });
  process.env.CKSTACK_AUTHOR = who;
  const s = filesStore({ dir: copy });
  const { id } = await s.appendNote("2", `from ${who}`);
  const note = (await s.listNotes("2")).notes.find((n) => n.id === id);
  check(note?.author === who, `${who}'s note records its author`);
  names.push(`${id}.md`);
  s.close();
}
check(names[0] !== names[1], `two copies name their new notes differently (${names.join(", ")})`);

// Merging both copies keeps both notes, in order after the shared one.
fs.copyFileSync(path.join(tmp, "bob", "notes", "2", names[1]), path.join(tmp, "alice", "notes", "2", names[1]));
{
  const s = filesStore({ dir: path.join(tmp, "alice") });
  const bodies = (await s.listNotes("2")).notes.map((n) => n.body);
  check(bodies.length === 3 && bodies[0] === "shared start", `the merged node lists all three notes: ${bodies.join(" | ")}`);
  const next = await s.appendNote("2", "after the merge");
  check(/^2-3-r[0-9a-f]{8}$/.test(next.id), `the note after a merge takes the next sequence number: ${next.id}`);
  s.close();
}

// A note written before this change has no author and still reads; a seeded id keeps its sequence number.
{
  const s = filesStore({ dir: base });
  await s.importNote("2", "2-7", "seeded");
  const notes = (await s.listNotes("2")).notes;
  check(notes.at(-1).id === "2-7", "a seeded note keeps its id and order");
  s.close();
  const file = path.join(base, "notes", "2", "2-7.md");
  fs.writeFileSync(file, fs.readFileSync(file, "utf8").replace(/^author: .*\n/m, ""));
  const again = filesStore({ dir: base });
  check((await again.listNotes("2")).notes.at(-1).author === null, "a note with no author line reads as author null");
  again.close();
}

// Unresolved conflict markers: the store does not open, and says which file.
const markers = "<<<<<<< HEAD\nmine\n=======\ntheirs\n>>>>>>> other";
for (const [kind, rel] of [["note", "notes/2/2-7.md"], ["document", "documents/5.md"], ["node", "nodes/2.md"]]) {
  const copy = path.join(tmp, `conflict-${kind}`);
  fs.cpSync(base, copy, { recursive: true });
  fs.appendFileSync(path.join(copy, rel), `${markers.replace(/\n/g, "\r\n")}\r\n`);
  const message = await errorOf(async () => filesStore({ dir: copy }).close());
  check(message.includes("conflict") && message.includes(path.basename(rel)), `a ${kind} with conflict markers is refused: ${message || "it opened"}`);
  check(!fs.existsSync(path.join(copy, ".lock")), `the lock is released after refusing the ${kind}`);
}

// A write that would make the store unreadable is refused; ordinary text with a row of equals signs is not.
{
  const s = filesStore({ dir: base });
  check((await errorOf(() => s.appendNote("2", markers))).includes("conflict"), "a note holding conflict markers is not written");
  check((await errorOf(() => s.writeDocument("5", markers, 1))).includes("conflict"), "a document holding conflict markers is not written");
  check((await errorOf(() => s.appendNote("2", "Title\n=======\nindented:\n  <<<<<<< HEAD"))) === "", "a heading underline and indented markers are accepted");
  s.close();
}
process.exit(failed ? 1 : 0);
JS

bun "$tmp/sharing.mjs" "$here" "$tmp" || exit 1
echo "PASS: skills/store-contract/scripts/test-store-sharing.sh"
