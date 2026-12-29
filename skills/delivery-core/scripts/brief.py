#!/usr/bin/env python3
"""Join the project's common brief and a slice's task brief, and refuse one with an empty heading (study S2, D1
and D5). Exit 0 and the brief is written to --out; exit 1 and the empty headings are named; exit 2 on a file
that cannot be read."""
import argparse
import hashlib
import re
import sys
from pathlib import Path

HEADINGS = ("Objective", "Intent", "Boundaries", "Files", "Test command", "Decisions already made", "Known traps",
            "Links", "If something is missing", "Report")


def sections(text: str) -> dict:
    """{heading: body} for each "## heading". `none` is a body; blank is not."""
    parts = re.split(r"^## +(.+?)\s*$", text, flags=re.M)
    return {parts[i]: parts[i + 1].strip() for i in range(1, len(parts), 2)}


def compose(common: str, task: str):
    """(brief, empty headings). A task's entry follows the common one under the same heading."""
    a, b = sections(common), sections(task)
    merged = {h: "\n".join(x for x in (a.get(h), b.get(h)) if x) for h in HEADINGS}
    for extra in [*a, *b]:
        if extra not in merged:
            merged[extra] = "\n".join(x for x in (a.get(extra), b.get(extra)) if x)
    empty = [h for h in HEADINGS if not merged[h]]
    body = "".join(f"## {h}\n{text}\n\n" for h, text in merged.items() if text)
    version = hashlib.sha256(common.encode()).hexdigest()[:8]
    marker = f"brief v1 common={version} sha={hashlib.sha256(body.encode()).hexdigest()[:8]}"
    return body + marker + "\n", empty


def main(argv: list) -> int:
    parser = argparse.ArgumentParser(description="Compose and check a worker's brief.")
    parser.add_argument("--common", required=True); parser.add_argument("--task", required=True)
    parser.add_argument("--out", required=True)
    args = parser.parse_args(argv)
    try:
        common = Path(args.common).read_text(encoding="utf-8")
        brief, empty = compose(common, Path(args.task).read_text(encoding="utf-8"))
    except (OSError, UnicodeError) as error:
        print(f"cannot read: {error}")
        return 2
    if empty:
        print("empty headings (write none rather than leave one out): " + ", ".join(empty))
        return 1
    Path(args.out).write_text(brief, encoding="utf-8")
    print(brief.strip().splitlines()[-1])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
