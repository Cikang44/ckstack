#!/usr/bin/env bash
# Facts as items (decision D1 option c, D2 option d): a fact may be a child item of the ledger, cited as `F16 [KEY]`,
# and the validator must keep accepting the legacy form, a fact held as a ledger comment cited as `F1`.
# Seeded on a files store through its own adapter, with no service behind it. Exits 0 only if each case gives the
# expected exit code and message.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../../.." && pwd)"
validator="$here/validate-run.js"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

cat > "$work/seed.mjs" <<'JS'
// argv: <repo root> <store dir> [dup]
import path from "node:path";
import { pathToFileURL } from "node:url";

const [repo, dir, mode] = process.argv.slice(2);
const { filesStore, initFilesStore } = await import(pathToFileURL(path.join(repo, "skills/store-contract/files/adapter.ts")).href);
initFilesStore(dir);
const s = filesStore({ dir });
// The study: root 1, charter, ledger 3 with a legacy note fact F1, and fact items under the ledger.
await s.createNode({ id: "1", title: "[STUDY] fact items", parent: null });
await s.createNode({ id: "2", title: "[CHARTER] question", parent: "1", body: "question" });
await s.createNode({ id: "3", title: "[LEDGER] Facts", parent: "1" });
await s.createNode({ id: "8", title: "[D1] where a fact lives", parent: "1" });
// The root's own [REPORT] node is required; each case names its report with --report.
await s.createNode({ id: "rp", title: "[REPORT] fact items", parent: "1", body: "" });
await s.appendNote("8", "Evidence: facts are on [LEDGER] (node 3).");
await s.appendNote("3", "**F1** a legacy fact, held as a comment.\n\nGrade: V");
await s.createNode({ id: "4", title: "F2 — a fact held as an item", parent: "3", body: "Sources: example. Quote: \"x\"" });
await s.createNode({ id: "5", title: "[S1] a spike under the ledger is not a fact", parent: "3" });
if (mode === "dup") await s.createNode({ id: "6", title: "F1 — duplicates the legacy note", parent: "3" });
await s.createNode({ id: "7", title: "F7 — held outside the ledger", parent: "1" });
await s.createNode({ id: "9", title: "an unrelated issue", parent: "1" });
// Reports: each is a child of the ledger, so the root keeps exactly one [REPORT] requirement out of the way.
await s.createNode({ id: "r1", title: "report, legacy only", parent: "3", body: "F1 is established." });
await s.createNode({ id: "r2", title: "report, keyed item and legacy", parent: "3", body: "F1 holds, and F2 [4] holds too." });
await s.createNode({ id: "r3", title: "report, bare item cite", parent: "3", body: "F2 holds." });
await s.createNode({ id: "r4", title: "report, key names another node", parent: "3", body: "F2 [9] holds." });
await s.createNode({ id: "r5", title: "report, key names nothing", parent: "3", body: "F2 [nope] holds." });
await s.createNode({ id: "r6", title: "report, spike is not a fact", parent: "3", body: "F1 holds." });
await s.createNode({ id: "r7", title: "report, item outside the ledger", parent: "3", body: "F7 [7] holds." });
s.close();
JS

fails=0
check() { # check <label> <expected exit> <expected text> <report id>
  local label="$1" want="$2" text="$3" rid="$4" out code
  out="$(bun "$validator" --store files --store-dir "$work/store" --root 1 --report "$rid" 2>&1)"
  code=$?
  if [ "$code" -ne "$want" ]; then
    echo "FAIL $label: exit $code, expected $want"; echo "$out" | sed 's/^/    /'; fails=$((fails+1)); return
  fi
  if [ -n "$text" ] && ! grep -q -- "$text" <<<"$out"; then
    echo "FAIL $label: exit $code, but the output lacks: $text"; echo "$out" | sed 's/^/    /'; fails=$((fails+1)); return
  fi
  echo "ok   $label (exit $code)"
}

bun "$work/seed.mjs" "$repo" "$work/store" || { echo "FAIL: could not seed the store"; exit 1; }

check "legacy: a fact held as a ledger comment still validates" 0 "report cites 1 fact(s)" r1
check "keyed: F2 [4] names its item, with a legacy citation alongside" 0 "report cites 2 fact(s)" r2
check "bare: an item fact cited without its key is a defect" 1 "held as ledger items without their key" r3
check "wrong key: F2 [9] names a node that is not the item" 1 "is not the item that holds F2" r4
check "unknown key: F2 [nope] names nothing" 1 "is not the item that holds F2" r5
check "a spike item under the ledger is not counted as a fact" 0 "ledger holds 2" r6
check "an item outside the ledger cannot hold a fact for the ledger" 1 "is not the item that holds F7" r7

# A note and an item cannot carry the same fact ID: a second store holds F1 as a note and as an item.
mkdir -p "$work/dup"
bun "$work/seed.mjs" "$repo" "$work/dupstore" dup || { echo "FAIL: could not seed the duplicate store"; exit 1; }
out="$(bun "$validator" --store files --store-dir "$work/dupstore" --root 1 --report r1 2>&1)"
code=$?
if [ "$code" -eq 1 ] && grep -q "duplicate fact ID F1" <<<"$out"; then
  echo "ok   a note and an item with the same fact ID are reported as a duplicate (exit 1)"
else
  echo "FAIL a note and an item with the same fact ID: exit $code"; echo "$out" | sed 's/^/    /'; fails=$((fails+1))
fi

if [ "$fails" -ne 0 ]; then echo "fact items: $fails check(s) failed"; exit 1; fi
echo "fact items: a fact may be an item cited with its key, and the legacy comment form still validates"
