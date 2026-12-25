#!/usr/bin/env bash
# Checks the generated itsaplan client (DEC-003, S-014):
#   1. the contract's sha256 matches openapi.lock.json
#   2. skills/store-contract/itsaplan/client.generated.ts exists
#   3. it has a type for each configured operation and for no other operation
#   4. regenerating from the contract gives a byte-identical file
# The contract is outside the repo. Its path is required in ITSAPLAN_CONTRACT (no default).
# The contract is read here and is never copied into the repo.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -W 2>/dev/null || pwd)"
. "$root/scripts/lib/testenv.sh"
itsaplan="$root/skills/store-contract/itsaplan"
contract="${ITSAPLAN_CONTRACT:-}"
lock="$itsaplan/openapi.lock.json"
config="$itsaplan/openapi.config.json"
client="$itsaplan/client.generated.ts"
generator="$root/scripts/generate-itsaplan-client.js"

tmp="$(tmpdir)"
trap 'rm -rf "$tmp"' EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

# The hook and CI set CKSTACK_SKIP_CONTRACT=1 where the private contract is not available. Run by hand, it still fails.
if [ -z "$contract" ] && [ "${CKSTACK_SKIP_CONTRACT:-}" = 1 ]; then echo "SKIP itsaplan client check: no contract on this machine"; exit 0; fi
[ -n "$contract" ] || fail "set ITSAPLAN_CONTRACT to the path of the pinned itsaplan contract (openapi-1.15.0.json)"
[ -f "$contract" ] || fail "contract not found at $contract (set ITSAPLAN_CONTRACT)"
[ -f "$lock" ] || fail "lock file missing: $lock"
[ -f "$config" ] || fail "config missing: $config"
[ -f "$generator" ] || fail "generator missing: $generator"

# 1. The contract must be the pinned one.
lock_sha="$(bun_eval 'process.stdout.write(JSON.parse(await Bun.file(argv[0]).text()).sha256)' "$lock")"
actual_sha="$(sha256sum "$contract" | cut -d' ' -f1)"
[ "$actual_sha" = "$lock_sha" ] || fail "contract sha256 $actual_sha does not match lock $lock_sha"
echo "ok: contract sha256 matches lock ($lock_sha)"

# 2. The generated client must exist.
[ -f "$client" ] || fail "generated client missing: $client (run: bun scripts/generate-itsaplan-client.js <contract>)"
echo "ok: client exists ($client)"

# 3. Exactly the configured operations are typed.
cat > "$tmp/assert-operations.mjs" <<'JS'
import fs from "node:fs";

const [contractPath, configPath, clientPath] = process.argv.slice(2);
const contract = JSON.parse(fs.readFileSync(contractPath, "utf8"));
const config = JSON.parse(fs.readFileSync(configPath, "utf8"));
const text = fs.readFileSync(clientPath, "utf8");
const METHODS = new Set(["get", "put", "post", "delete", "options", "head", "patch", "trace"]);
const fails = [];

const configuredIds = new Set();
const configuredPaths = new Set();
for (const op of config.operations) {
  const operation = contract.paths?.[op.path]?.[op.method.toLowerCase()];
  if (!operation?.operationId) {
    fails.push(`configured operation is not in the contract: ${op.method} ${op.path}`);
    continue;
  }
  configuredIds.add(operation.operationId);
  configuredPaths.add(op.path);
}

const escapeRe = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
// A type for an operation is an object entry keyed by its operationId.
const defines = (id) => new RegExp(`^\\s*"?${escapeRe(id)}"?\\s*:\\s*\\{`, "m").test(text);
// Any mention of an operationId as a whole identifier.
const mentions = (id) => new RegExp(`(?<![A-Za-z0-9_])${escapeRe(id)}(?![A-Za-z0-9_])`).test(text);

for (const id of configuredIds) {
  if (!defines(id)) fails.push(`no type for configured operation ${id}`);
}
for (const p of configuredPaths) {
  if (!text.includes(`"${p}"`)) fails.push(`no type for configured path ${p}`);
}

for (const [p, item] of Object.entries(contract.paths ?? {})) {
  for (const m of Object.keys(item)) {
    if (!METHODS.has(m)) continue;
    const id = item[m]?.operationId;
    if (!id || configuredIds.has(id)) continue;
    if (mentions(id)) fails.push(`unconfigured operation present in client: ${id} (${m.toUpperCase()} ${p})`);
  }
  if (!configuredPaths.has(p) && text.includes(`"${p}"`)) {
    fails.push(`unconfigured path present in client: ${p}`);
  }
}

if (fails.length > 0) {
  for (const f of fails) console.error(`FAIL: ${f}`);
  process.exit(1);
}
console.log(`ok: ${configuredIds.size} configured operations typed, no other operation present`);
JS

if ! bun "$tmp/assert-operations.mjs" "$contract" "$config" "$client"; then
  fail "client does not match the configured operations"
fi

# 4. Regenerating from the contract must reproduce the file byte for byte.
if ! bun "$generator" "$contract" "$tmp/regenerated.ts" > "$tmp/generator.log" 2>&1; then
  cat "$tmp/generator.log" >&2
  fail "generator failed"
fi
if ! cmp -s "$tmp/regenerated.ts" "$client"; then
  fail "client.generated.ts is not the output of the generator; regenerate it"
fi
echo "ok: regenerating from the contract is byte-identical"

echo "PASS: itsaplan client check"
