#!/usr/bin/env python3
"""Intake for ck-deliver. S2 of the plan.

classify: is a prompt a task, a question, a study request, or unclear? Fails closed: anything that is
not clearly a task or a question asks the requester. A study request is never started here.
frame:    does a drafted frame carry the fields `ck-ship` step 1 requires, and has a human confirmed the tier?

The agent drafts the frame; this code decides whether it is complete. It cannot tell who wrote the
confirmation, so a confirmation is only as trustworthy as the person who may edit the file.

Usage: intake.py classify "<prompt>"   |   intake.py frame <frame file>
"""
import json
import re
import sys
from pathlib import Path

TASK_VERBS = {"add", "fix", "implement", "build", "create", "remove", "rename", "change", "update", "write",
              "wire", "make", "refactor", "migrate", "delete", "replace", "move", "extract", "split", "drop",
              "introduce", "support", "enable", "disable", "revert", "port"}
QUESTION_STARTS = {"what", "why", "how", "where", "when", "which", "who", "whom", "whose", "does", "do", "is",
                   "are", "was", "were", "can", "could", "should", "would", "will", "shall", "did"}
STUDY = re.compile(r"\bstud(?:y|ies)\b", re.IGNORECASE)
POLITE = re.compile(r"^(?:please\s+)?(?:(?:can|could|would|will)\s+you\s+)?(?:please\s+)?", re.IGNORECASE)


def classify(prompt: str) -> dict:
    text = (prompt or "").strip()
    words = re.findall(r"[a-z0-9'-]+", text.lower())
    if len(words) < 3:
        return {"kind": "unclear", "reason": "too short to be a request; ask the requester what they want"}
    stripped = POLITE.sub("", text)
    polite = stripped != text
    rest = re.findall(r"[a-z0-9'-]+", stripped.lower())
    first = rest[0] if rest else ""
    task_first = first in TASK_VERBS
    if STUDY.search(text):
        if task_first:
            return {"kind": "unclear", "reason": "asks for a change and a study together; split them, because a human commissions a study"}
        return {"kind": "study", "reason": "a study spends money and time, so a human decides; it is not started here"}
    if task_first:
        return {"kind": "task", "reason": f"starts with the change verb '{first}'"}
    if (not polite and first in QUESTION_STARTS) or text.endswith("?"):
        return {"kind": "question", "reason": "a question is answered on the item, not delivered"}
    return {"kind": "unclear", "reason": "neither a clear change nor a clear question; ask the requester"}


FIELDS = [("requirement id", r"Requirement id"), ("problem", r"Problem"), ("non-goals", r"Non-goals"),
          ("success measure", r"Success measure"), ("blast radius", r"Blast radius"),
          ("tier confirmation", r"Tier confirmed by")]
AGENT = re.compile(r"\b(agent|orchestrator|[a-z]+-deliver)\b", re.IGNORECASE)
PLACEHOLDERS = {"", "none", "n/a", "na", "tbd", "todo", "-", "?", "unknown"}


def _clean(value: str) -> str:
    return value.strip().strip("*`").strip().rstrip(".").strip()


def validate_frame(text: str) -> dict:
    found, missing = {}, []
    for label, name in FIELDS:
        rx = re.compile(rf"^[ \t]*(?:[-*][ \t]+)?\**{name}[ \t]*:[ \t]*\**[ \t]*(.*)$", re.IGNORECASE | re.MULTILINE)
        values = rx.findall(text)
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
    if len(argv) == 2 and argv[0] == "classify":
        print(json.dumps(classify(argv[1])))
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
