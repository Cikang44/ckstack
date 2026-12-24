#!/usr/bin/env bash
# Oracle for FR-002: a mismatch between a store operation's declared shape and a caller's use is reported by a
# machine before any test runs. The check seeds a temporary project in which an operation declares a required
# field and a caller omits it; the compiler must fail and name the field. The real store operations are checked too (below). A control caller that supplies every
# field must compile, so the failure comes from the omission and not from a broken fixture. Finally the repo's
# own tsconfig project must type-check.
set -u
root="$(cd "$(dirname "$0")/.." && pwd -W 2>/dev/null || pwd)"
. "$root/scripts/lib/testenv.sh"
tmp="$(tmpdir)"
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

# 4. The real store operation: a caller passes a wrong type to the files store's listNodes (labels must be strings).
# The fixture imports the real facade by absolute path and resolves the repo's bun type roots, so the check is against
# the operation as it is declared, not a copy of it.
real_tsconfig() { # real_tsconfig <dir>
  mkdir -p "$1"
  printf '{ "compilerOptions": { "target": "ES2022", "module": "ESNext", "moduleResolution": "bundler", "strict": true,\n  "noEmit": true, "skipLibCheck": true, "verbatimModuleSyntax": true, "allowImportingTsExtensions": true,\n  "typeRoots": ["%s/node_modules/@types"], "types": ["bun"] }, "include": ["*.ts"] }\n' "$root" > "$1/tsconfig.json"
}
facade="$root/skills/store-contract/scripts/study-store.ts"
real_bad="$tmp/real-bad"
real_tsconfig "$real_bad"
printf 'import { createStore } from "%s";\nconst store = createStore({ kind: "files", dir: "/tmp/x" });\nstore.listNodes({ labels: 5 });\n' "$facade" > "$real_bad/caller.ts"
if out=$(tsc "$real_bad/tsconfig.json"); then
  echo "FAIL: a call to the real store's listNodes with labels: 5 compiled"
  exit 1
fi
if ! printf '%s\n' "$out" | grep -q "caller.ts(3,.*'number' is not assignable to type 'Id\[\]'"; then
  echo "FAIL: the real store's listNodes error is not reported at the labels argument (line 3) with its declared type"
  printf '%s\n' "$out"
  exit 1
fi

# 5. Control: the same real operation with a correct argument must compile.
real_ok="$tmp/real-ok"
real_tsconfig "$real_ok"
printf 'import { createStore } from "%s";\nconst store = createStore({ kind: "files", dir: "/tmp/x" });\nstore.listNodes({ labels: ["a"] });\n' "$facade" > "$real_ok/caller.ts"
if ! out=$(tsc "$real_ok/tsconfig.json"); then
  echo "FAIL: the control call to the real store's listNodes did not compile"
  printf '%s\n' "$out"
  exit 1
fi

echo "type gate: an omitted required field is reported by name; a complete call compiles; the repo's tsconfig project type-checks"
