#!/usr/bin/env python3
"""Check every skills/<name>/SKILL.md frontmatter against the skill validators' rules.

The allowed keys and the frontmatter rules are the ones skill-creator's quick_validate.py applies (the copy
recorded in scripts/test-check-skills.sh). A key outside that set fails unless
scripts/skill-frontmatter-exceptions.json documents it for that skill. A documented exception that no longer
matches the file also fails, so the list cannot go stale.

Rules per field: name and description are strings; name is kebab-case, at most 64 characters; description is
at most 1024 characters with no angle brackets; compatibility, when present, is a string of at most 500
characters.

Usage: check-skills.py [--skills-dir DIR] [--exceptions FILE]
Exit 0 when every finding is documented; 1 otherwise.
"""
import argparse
import json
import os
import re
import sys

import yaml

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
        try:
            fields = yaml.safe_load(block)
        except yaml.YAMLError:
            problems.append(f"{name}: frontmatter is not valid YAML")
            continue
        if not isinstance(fields, dict):
            problems.append(f"{name}: frontmatter is not a mapping")
            continue

        skill_name = fields.get("name")
        if skill_name is None or (isinstance(skill_name, str) and not skill_name.strip()):
            problems.append(f"{name}: missing name")
        elif not isinstance(skill_name, str):
            problems.append(f"{name}: name must be a string, got {type(skill_name).__name__}")
        else:
            skill_name = skill_name.strip()
            if not KEBAB.match(skill_name) or skill_name.startswith("-") or skill_name.endswith("-") or "--" in skill_name:
                problems.append(f"{name}: name '{skill_name}' is not kebab-case")
            if len(skill_name) > 64:
                problems.append(f"{name}: name is {len(skill_name)} characters; at most 64 are allowed")

        description = fields.get("description")
        if description is None or (isinstance(description, str) and not description.strip()):
            problems.append(f"{name}: missing description")
        elif not isinstance(description, str):
            problems.append(f"{name}: description must be a string, got {type(description).__name__}")
        else:
            description = description.strip()
            if re.search(r"[<>]", description):
                problems.append(f"{name}: description contains angle brackets (< or >)")
            if len(description) > 1024:
                problems.append(f"{name}: description is {len(description)} characters; at most 1024 are allowed")

        compatibility = fields.get("compatibility")
        if compatibility is not None:
            if not isinstance(compatibility, str):
                problems.append(f"{name}: compatibility must be a string, got {type(compatibility).__name__}")
            elif len(compatibility) > 500:
                problems.append(f"{name}: compatibility is {len(compatibility)} characters; at most 500 are allowed")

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
