#!/usr/bin/env bash
# Oracle for FR-002: a mismatch between a store operation's declared shape and a caller's use is reported by a
# machine before any test runs. The check seeds a temporary project in which an operation declares a required
# field and a caller omits it; the compiler must fail and name the field. A control caller that supplies every
# field must compile, so the failure comes from the omission and not from a broken fixture. Finally the repo's
# own tsconfig project must type-check.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# The repo's pinned TypeScript, run from the repo root against the project given as the argument.
tsc() { (cd "$root" && bunx tsc -p "$1" --noEmit) 2>&1; }

ops_src='export interface AddNodeInput {
  id: string;
  title: string;
}

export function addNode(input: AddNodeInput): string {
  return input.id + ":" + input.title;
}'

tsconfig_src='{
  "compilerOptions": {
    "target": "ES2022",
    "module": "ESNext",
    "moduleResolution": "bundler",
    "strict": true,
    "noEmit": true,
    "types": []
  },
  "include": ["*.ts"]
}'

# seed <dir> <caller source>: a temporary project with the operation, its tsconfig and one caller.
seed() {
  mkdir -p "$1"
  printf '%s\n' "$ops_src" > "$1/ops.ts"
  printf '%s\n' "$tsconfig_src" > "$1/tsconfig.json"
  printf '%s\n' "$2" > "$1/caller.ts"
}

# 1. A caller that omits the required field must fail, and the compiler output must name the field.
bad="$tmp/bad"
seed "$bad" 'import { addNode } from "./ops";
addNode({ id: "n1" });'
if out=$(tsc "$bad/tsconfig.json"); then
  echo "FAIL: a call that omits the required field 'title' compiled"
  exit 1
fi
if ! printf '%s\n' "$out" | grep -q "'title'"; then
  echo "FAIL: the compiler failed but did not name the missing field 'title'"
  printf '%s\n' "$out"
  exit 1
fi

# 2. Control: the same operation with every field supplied must compile.
ok="$tmp/ok"
seed "$ok" 'import { addNode } from "./ops";
addNode({ id: "n1", title: "t" });'
if ! out=$(tsc "$ok/tsconfig.json"); then
  echo "FAIL: the control call that supplies every field did not compile"
  printf '%s\n' "$out"
  exit 1
fi

# 3. The repo's own tsconfig project must type-check.
if ! out=$(tsc "$root/tsconfig.json"); then
  echo "FAIL: the repo's tsconfig.json project does not type-check"
  printf '%s\n' "$out"
  exit 1
fi

echo "type gate: an omitted required field is reported by name; a complete call compiles; the repo's tsconfig project type-checks"
