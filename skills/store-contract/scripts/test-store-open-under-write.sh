#!/usr/bin/env bash
# FR-106 (S-001): a session can open a study store while another session writes to the same store. The first
# session is stood in for by a holder process: it takes the folder lock and the index's write lock, writes a note
# the index does not yet hold, and releases both after two seconds. A second session opens the store during that
# write. Checks: the open returns without error, the note applied before the write and the note written during it
# are both listed, the index finds the note written during the write, and the store takes a write afterwards.
set -u
here="$(cd "$(dirname "$0")/../../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/holder.mjs" <<'JS'
// A stand-in for a session in the middle of a write to a study store.
// argv: <store dir> <hold ms> <note seq> <note body> <ready file, or - for none>
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { Database } from "bun:sqlite";

const [dir, holdMs, seq, body, readyFile] = process.argv.slice(2);
const lock = path.join(dir, ".lock");
// The folder lock, taken the way a writer takes it: the pid is written to a temporary file, then linked into place.
const tmp = path.join(dir, `.lock.${process.pid}.${crypto.randomUUID()}.tmp`);
fs.writeFileSync(tmp, String(process.pid), { flag: "wx" });
fs.linkSync(tmp, lock);
fs.rmSync(tmp, { force: true });
// The write's note, in the store's file format, not yet indexed.
const id = `2-${seq}`;
fs.mkdirSync(path.join(dir, "notes", "2"), { recursive: true });
const head = [`id: ${JSON.stringify(id)}`, `nodeId: "2"`, `seq: ${Number(seq)}`, "replyTo: null", `createdAt: ${JSON.stringify(new Date().toISOString())}`];
fs.writeFileSync(path.join(dir, "notes", "2", `${id}.md`), `---\n${head.join("\n")}\n---\n${body}\n`, { flag: "wx" });
// Optionally, the index write in progress: a write transaction on index.sqlite until the hold ends.
let db = null;
if (readyFile !== "-") {
  db = new Database(path.join(dir, "index.sqlite"));
  db.exec("BEGIN IMMEDIATE");
  fs.writeFileSync(readyFile, "ready");
}
await new Promise((resolve) => setTimeout(resolve, Number(holdMs)));
if (db) {
  db.exec("COMMIT");
  db.close();
}
fs.rmSync(lock, { force: true });
JS

cat > "$tmp/open.mjs" <<'JS'
// argv: <repo root> <temp dir>
import fs from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";

const [repo, tmp] = process.argv.slice(2);
const dir = path.join(tmp, "store");
const lock = path.join(dir, ".lock");
const ready = path.join(tmp, "ready");
const { openStore } = await import(pathToFileURL(path.join(repo, "skills/store-contract/scripts/study-store.ts")).href);
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const fail = (message) => {
  console.error(`FAIL: ${message}`);
  process.exit(1);
};
const guard = setTimeout(() => fail("timed out after 60 s"), 60_000);

const made = await openStore({ kind: "files", dir, create: true });
await made.createNode({ id: "2", title: "[LEDGER] Facts", labels: ["ledger"] });
const before = await made.appendNote("2", "F-applied-before-the-write");
made.close();

// The first session's write in progress: the holder takes the folder lock and an index write transaction, and
// holds them for two seconds.
const holder = Bun.spawn([process.execPath, path.join(tmp, "holder.mjs"), dir, "2000", "2", "F-written-during-the-open", ready], { stdout: "inherit", stderr: "inherit" });
for (let i = 0; !fs.existsSync(ready); i++) {
  if (i > 500) fail("the holder never started its write");
  await sleep(10);
}
if (!fs.existsSync(lock)) fail("the write in progress had already finished before the open");

// The second session opens the store while that write is in progress.
let second;
try {
  second = await openStore({ kind: "files", dir });
} catch (error) {
  fail(`opening the store during a write failed: ${error.message}`);
}
const listed = (await second.listNotes("2")).notes.map((n) => n.id);
if (!listed.includes(before.id)) fail(`the note applied before the write is missing after the open: ${listed.join(", ")}`);
if (!listed.includes("2-2")) fail(`the note written during the write is missing after the open: ${listed.join(", ")}`);
const hits = (await second.searchNotes("written during")).notes.map((n) => n.id);
if (!hits.includes("2-2")) fail(`the index does not find the note written during the write: ${hits.join(", ")}`);
const later = await second.appendNote("2", "F-after-the-open");
if (!/^2-3-r[0-9a-f]{8}$/.test(later.id)) fail(`a write after the open should take seq 3, got ${later.id}`);
if ((await holder.exited) !== 0) fail("the holder exited with an error");
clearTimeout(guard);
second.close();
console.log(`open under write: the second session opened the store during a write, listed ${listed.length} notes, found the note written during the write in the index, and then wrote ${later.id}`);
JS

bun "$tmp/open.mjs" "$here" "$tmp"
