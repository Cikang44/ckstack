#!/usr/bin/env python3
"""Intake for delivery-core. S2 of the plan.

classify: the agent reads the prompt and labels it; this code checks the label. "unsure" asks the requester.
          A study request is never started here.
frame:    does a drafted frame carry the fields `ck-ship` step 1 requires, and has a human confirmed the tier?

The agent drafts the frame; this code decides whether it is complete. It cannot tell who wrote the
confirmation, so a confirmation is only as trustworthy as the person who may edit the file.

A frame marked "Vulnerability fix: yes" also names the root cause and where the same class of bug was searched for.

Usage: intake.py classify --kind task|question|study|unsure "<prompt>"   |   intake.py frame <frame file>
"""
import json
import re
import sys
from pathlib import Path

# What each label leads to. Fails closed: an empty prompt or "unsure" asks the requester.
LABELS = {
    "task": "the agent read this as a change to deliver",
    "question": "a question is answered on the item, not delivered",
    "study": "a study spends money and time, so a human decides; it is not started here",
    "unsure": "the agent could not tell a change from a question; ask the requester",
}


def classify(prompt: str, label: str) -> dict:
    if label not in LABELS:
        raise ValueError(f"unknown label {label!r}: use one of {', '.join(LABELS)}")
    if not (prompt or "").strip():
        return {"kind": "unclear", "reason": "the prompt is empty; ask the requester what they want"}
    return {"kind": "unclear" if label == "unsure" else label, "reason": LABELS[label]}


FIELDS = [("requirement id", r"Requirement id"), ("problem", r"Problem"), ("non-goals", r"Non-goals"),
          ("success measure", r"Success measure"), ("blast radius", r"Blast radius"),
          ("tier confirmation", r"Tier confirmed by")]
AGENT = re.compile(r"\b(agent|orchestrator|[a-z]+-deliver)\b", re.IGNORECASE)
PLACEHOLDERS = {"", "none", "n/a", "na", "tbd", "todo", "-", "?", "unknown"}


def _clean(value: str) -> str:
    return value.strip().strip("*`").strip().rstrip(".").strip()


VULNERABILITY_FIELDS = [("root cause", r"Root cause"), ("same class searched", r"Same class searched")]


def _values(name: str, text: str) -> list:
    rx = re.compile(rf"^[ \t]*(?:[-*][ \t]+)?\**{name}[ \t]*:[ \t]*\**[ \t]*(.*)$", re.IGNORECASE | re.MULTILINE)
    return rx.findall(text)


def validate_frame(text: str) -> dict:
    found, missing = {}, []
    marks = {_clean(v).lower() for v in _values("Vulnerability fix", text)}
    if marks - {"yes", "no"}:
        missing.append("vulnerability fix: write yes or no, or leave the line out")
    for label, name in FIELDS + (VULNERABILITY_FIELDS if "yes" in marks else []):
        values = _values(name, text)
        if len(values) > 1:
            missing.append(f"{label}: written {len(values)} times; one value is required")
        elif not values or _clean(values[0]).lower() in PLACEHOLDERS:
            missing.append(f"{label}: missing or a placeholder")
        else:
            found[label] = _clean(values[0])
    if "requirement id" in found and not re.fullmatch(r"FR-\d{3,}", found["requirement id"]):
        missing.append(f"requirement id: '{found['requirement id']}' is not FR-nnn")
    tier = None
    if "blast radius" in found:
        m = re.search(r"\btier\s*([0-9])\b", found["blast radius"], re.IGNORECASE)
        if m and m.group(1) in {"1", "2", "3"}:
            tier = m.group(1)
        else:
            missing.append("blast radius: names no tier from 1 to 3")
    # The code cannot tell who wrote the line, but it can refuse one that says an agent did.
    if tier == "3" and AGENT.search(found.get("tier confirmation", "")):
        missing.append("tier confirmation: a human confirms tier 3, not an agent")
    return {"ok": not missing, "missing": missing, "tier": tier}


def main(argv: list) -> int:
    if len(argv) == 4 and argv[0] == "classify" and argv[1] == "--kind" and argv[2] in LABELS:
        print(json.dumps(classify(argv[3], argv[2])))
        return 0
    if len(argv) == 2 and argv[0] == "frame":
        try:
            result = validate_frame(Path(argv[1]).read_text(encoding="utf-8"))
        except (OSError, UnicodeDecodeError) as error:
            print(json.dumps({"ok": False, "missing": [f"cannot read the frame: {error}"], "tier": None}))
            return 2
        print(json.dumps(result))
        return 0 if result["ok"] else 1
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
