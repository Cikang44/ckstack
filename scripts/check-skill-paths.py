#!/usr/bin/env python3
"""Checks that every repo path a skill document names exists (APIPE-353; F82).

A path counts when it is written as `skills/...` or `scripts/...` and ends in a known source or doc extension.
A path resolves if it exists relative to the repo root, or relative to the skill folder the document lives in
(some docs name `scripts/x.py` meaning their own skill's scripts). Paths containing wildcards, placeholders or
variables are skipped: they name a pattern, not a file.

`~/.agents/skills/...` lookups are counted and reported but never fail: they name an install location, which
differs per machine, and the fix for them is a relative lookup (APIPE-353, F90).

Usage: check-skill-paths.py [--root <repo root>]
Exit 0: every named path resolves. Exit 1: at least one does not (each is printed as MISSING). Exit 2: usage.
"""
import argparse
import re
import sys
from pathlib import Path

# A path preceded by ':' is a git revision citation (HEAD:skills/..., a history reference), not a working-tree path.
# The extension is matched whole: json is listed before js, and a word character may not follow it, so config.json is never read as config.js.
PATH_RE = re.compile(r"(?<![\w/.~:-])((?:skills|scripts)/[A-Za-z0-9_./-]+\.(?:md|ts|mjs|json|js|py|sh)(?![\w]))")
INSTALL_RE = re.compile(r"~/\.agents/skills/[A-Za-z0-9_./-]+")
SKIP_CHARS = ("*", "<", "{", "$", "...")


def documents(root: Path):
    """Every markdown document under skills/, as (path, its skill folder or None)."""
    for doc in sorted((root / "skills").glob("**/*.md")):
        rel = doc.relative_to(root / "skills")
        skill_dir = root / "skills" / rel.parts[0] if len(rel.parts) > 1 else None
        yield doc, skill_dir


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=str(Path(__file__).resolve().parent.parent))
    try:
        args = ap.parse_args()
    except SystemExit:
        return 2
    root = Path(args.root).resolve()
    if not (root / "skills").is_dir():
        print(f"no skills/ directory under {root}", file=sys.stderr)
        return 2

    checked = 0
    missing = []
    installed = 0
    for doc, skill_dir in documents(root):
        text = doc.read_text(encoding="utf-8", errors="replace")
        for lineno, line in enumerate(text.splitlines(), start=1):
            installed += len(INSTALL_RE.findall(line))
            for match in PATH_RE.finditer(line):
                token = match.group(1)
                if any(s in token for s in SKIP_CHARS):
                    continue
                checked += 1
                candidates = [root / token]
                if skill_dir is not None:
                    candidates.append(skill_dir / token)
                if not any(c.exists() for c in candidates):
                    missing.append((doc.relative_to(root), lineno, token))

    for rel, lineno, token in missing:
        print(f"MISSING {rel}:{lineno}: {token}")
    print(
        f"ok: {checked} repo paths checked; missing: {len(missing)}; "
        f"installed-root lookups (informational): {installed}"
    )
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
