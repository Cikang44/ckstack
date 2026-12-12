#!/usr/bin/env python3
"""Check every skills/<name>/SKILL.md frontmatter against the skill validators' rules.

The allowed keys and the name rule are the ones skill-creator's quick_validate.py and the agentskills
reference validator apply. A key outside that set fails unless scripts/skill-frontmatter-exceptions.json
documents it for that skill. A documented exception that no longer matches the file also fails, so the
list cannot go stale.

Usage: check-skills.py [--skills-dir DIR] [--exceptions FILE]
Exit 0 when every finding is documented; 1 otherwise.
"""
import argparse
import json
import os
import re
import sys

ALLOWED_KEYS = {"name", "description", "license", "allowed-tools", "metadata", "compatibility"}
HERE = os.path.dirname(os.path.abspath(__file__))
FRONT = re.compile(r"^---\n(.*?)\n---\n", re.S)
KEY = re.compile(r"^([A-Za-z][\w-]*):")
KEBAB = re.compile(r"^[a-z0-9-]+$")


def keys_of(text):
    m = FRONT.match(text)
    if not m:
        return None
    return [KEY.match(line).group(1) for line in m.group(1).splitlines() if KEY.match(line)], m.group(1)


def main():
    ap = argparse.ArgumentParser()
    repo = os.path.dirname(HERE)
    ap.add_argument("--skills-dir", default=os.path.join(repo, "skills"))
    ap.add_argument("--exceptions", default=os.path.join(HERE, "skill-frontmatter-exceptions.json"))
    args = ap.parse_args()

    with open(args.exceptions, encoding="utf-8") as fh:
        exceptions = json.load(fh)
    problems, used = [], set()

    for name in sorted(os.listdir(args.skills_dir)):
        path = os.path.join(args.skills_dir, name, "SKILL.md")
        if not os.path.isfile(path):
            continue
        with open(path, encoding="utf-8") as fh:
            parsed = keys_of(fh.read())
        if parsed is None:
            problems.append(f"{name}: no frontmatter")
            continue
        keys, block = parsed
        fm = dict(re.findall(r"^([A-Za-z][\w-]*):\s*(.*)$", block, re.M))
        for key in keys:
            if key in ALLOWED_KEYS:
                continue
            if key in exceptions.get(name, {}):
                used.add((name, key))
                continue
            problems.append(f"{name}: key '{key}' is not allowed and not documented")
        for key in exceptions.get(name, {}):
            if (name, key) not in used:
                problems.append(f"{name}: documented exception '{key}' no longer applies")
        skill_name = fm.get("name", "").strip().strip("'\"")
        if not skill_name:
            problems.append(f"{name}: missing name")
        elif not KEBAB.match(skill_name) or skill_name.startswith("-") or skill_name.endswith("-") or "--" in skill_name:
            problems.append(f"{name}: name '{skill_name}' is not kebab-case")
        if not fm.get("description", "").strip():
            problems.append(f"{name}: missing description")

    for line in problems:
        print("FAIL", line)
    for name, key in sorted(used):
        print(f"documented exception: {name} {key}")
    if problems:
        return 1
    print(f"ok: {len(os.listdir(args.skills_dir))} skill directories checked")
    return 0


if __name__ == "__main__":
    sys.exit(main())
