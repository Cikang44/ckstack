#!/usr/bin/env bash
# Oracle: the daemon's write queue never overlaps two writes, even after a write passes its time bound. A caller is
# told a write was not run only when it never will be; a write already running is reported as possibly applied.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
mod="${QUEUE_MODULE:-$here/write-queue.ts}"
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) mod="$(cygpath -m "$mod")" ;; esac
QUEUE_MODULE="$mod" exec timeout 60 bun -e '
const { createWriteQueue } = require(process.env.QUEUE_MODULE);
const queueWrite = createWriteQueue(200);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const log = [];
let failed = 0;
const check = (name, ok) => { console.log((ok ? "ok   " : "FAIL ") + name); if (!ok) failed++; };
const settle = (p) => p.then((v) => ({ v }), (e) => ({ error: e.message }));

async function main() {
  const slow = settle(queueWrite("s", async () => { log.push("A start"); await sleep(500); log.push("A lands"); return 1; }));
  const waiting = settle(queueWrite("s", async () => { log.push("B runs"); return 2; }));
  const a = await slow;
  const b = await waiting;
  await sleep(500);
  check("a write past its bound is reported as possibly applied", /may still be applied/.test(a.error ?? ""));
  check("a write that waited out its bound is reported as not run", /was not run/.test(b.error ?? ""));
  check("a write reported as not run never runs", !log.includes("B runs"));

  log.length = 0;
  const first = settle(queueWrite("t", async () => { log.push("C start"); await sleep(300); log.push("C lands"); }));
  await sleep(150);
  const next = settle(queueWrite("t", async () => { log.push("D runs"); return 4; }));
  await first;
  const d = await next;
  check("the next write starts only after the slow one ends", log.join(",") === "C start,C lands,D runs" && d.v === 4);

  const failing = await settle(queueWrite("u", async () => { throw new Error("boom"); }));
  const after = await settle(queueWrite("u", () => 5));
  check("a failed write does not block the next", failing.error === "boom" && after.v === 5);
  process.exit(failed ? 1 : 0);
}
main();
'
