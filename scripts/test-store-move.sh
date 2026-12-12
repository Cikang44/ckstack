#!/usr/bin/env bash
# Oracle for FR-011 slice 5: the store contract and rules are a skill of their own, and every link into it resolves.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
for f in skills/store-contract/SKILL.md skills/store-contract/references/store-contract.md skills/store-contract/references/store-rules.md; do
  [ -f "$root/$f" ] || { echo "missing $f"; exit 1; }
done
python3 - "$root" <<'PY' || exit 1
import os, re, sys, glob
root = sys.argv[1]
bad = []
links = 0
for md in glob.glob(os.path.join(root, "skills", "*", "**", "*.md"), recursive=True):
    text = open(md, encoding="utf-8").read()
    for target in re.findall(r"\]\(([^)]*store-(?:contract|rules)[^)]*)\)", text) + re.findall(r"`((?:\.\./)*[^`\s/]*/[^`\s]*store-(?:contract|rules)\.md)`", text):
        if target.startswith("http"):
            continue
        links += 1
        path = target.split("#", 1)[0]  # the anchor is not a file
        if not os.path.exists(os.path.normpath(os.path.join(os.path.dirname(md), path))):
            bad.append(f"{os.path.relpath(md, root)} -> {target}")
if bad:
    print("unresolved links:\n  " + "\n  ".join(bad))
    sys.exit(1)
print(f"store contract: {links} links into the store-contract skill resolve")
PY
bash "$root/scripts/test-store-rules.sh" >/dev/null || { echo "store rules oracle failed"; exit 1; }
echo "store-contract skill: files in place, links resolve, rules oracle passes"
