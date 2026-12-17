#!/usr/bin/env bash
# FR-107 (S-001): a write that arrives while another write to the same store is in progress waits for it, and is
# not refused. The write in progress is stood in for by a holder process: it takes the folder lock the way a writer
# does, writes one note, and releases the lock after two seconds. While the lock is held, this session appends a
# note. Checks: the append returns without error after the holder releases, the event loop keeps running during
# the wait, and both notes are in the store, this session's with the later seq.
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

cat > "$tmp/queue.mjs" <<'JS'
// argv: <repo root> <temp dir>
import fs from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";

const [repo, tmp] = process.argv.slice(2);
const dir = path.join(tmp, "store");
const lock = path.join(dir, ".lock");
const { openStore } = await import(pathToFileURL(path.join(repo, "skills/store-contract/scripts/study-store.ts")).href);
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const fail = (message) => {
  console.error(`FAIL: ${message}`);
  process.exit(1);
};
const guard = setTimeout(() => fail("timed out after 60 s"), 60_000);

const store = await openStore({ kind: "files", dir, create: true });
await store.createNode({ id: "2", title: "[LEDGER] Facts", labels: ["ledger"] });

// The write in progress: the holder takes the folder lock and keeps it for two seconds.
const holder = Bun.spawn([process.execPath, path.join(tmp, "holder.mjs"), dir, "2000", "1", "A-first-write", "-"], { stdout: "inherit", stderr: "inherit" });
for (let i = 0; !fs.existsSync(lock); i++) {
  if (i > 500) fail("the holder never took the folder lock");
  await sleep(10);
}

// This session's write arrives while the lock is held. It must wait for the holder, not be refused.
let ticks = 0;
const ticker = setInterval(() => {
  ticks += 1;
}, 20);
const started = Date.now();
let written;
try {
  written = await store.appendNote("2", "B-second-write");
} catch (error) {
  fail(`the second write was refused: ${error.message}`);
} finally {
  clearInterval(ticker);
}
const waited = Date.now() - started;
if (waited < 1000) fail(`the second write did not wait for the holder (${waited} ms)`);
if (ticks < 5) fail(`the event loop did not run during the wait (${ticks} timer ticks in ${waited} ms)`);
if ((await holder.exited) !== 0) fail("the holder exited with an error");

const notes = (await store.listNotes("2")).notes;
const found = notes.map((n) => `${n.id}: ${n.body}`).join("; ");
if (notes.length !== 2 || notes[0].body !== "A-first-write" || notes[1].body !== "B-second-write" || notes[1].id !== written.id) {
  fail(`both writes should be in the store, in order: ${found}`);
}
if ((await store.searchNotes("B-second-write")).notes.length !== 1) fail("the second write is not in the index");
clearTimeout(guard);
store.close();
console.log(`writer queue: the second write waited ${waited} ms behind the first with no error, with ${ticks} event-loop ticks; both writes are in the store (${found})`);
JS

bun "$tmp/queue.mjs" "$here" "$tmp"
