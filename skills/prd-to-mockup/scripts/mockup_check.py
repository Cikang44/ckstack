#!/usr/bin/env python3
"""Check a feature's mockup against its locked spec (prd-to-mockup, APIPE-399).

  mockup_check.py <feature-dir>

Reads specs/<feature>/spec.md (its UI requirements carry `screen: <name>`), spec.lock, and
mockup/{index.html, screens.json, review.md}. Exit 0 clean, 1 blocking defect, 2 usage or read error.
A feature with no UI requirements exits 0: the step is skipped.
"""
from __future__ import annotations

import hashlib
import json
import re
import sys
from pathlib import Path

# chain.py ships in the sibling skill, prd-pipeline. Both sit under skills/ in the repo and in a copy-install.
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "prd-pipeline" / "scripts"))
import chain  # noqa: E402

# A reference to an external host from the page: src, href or action, or a url() in a style.
EXTERNAL = re.compile(r"""(?i)(?:src|href|action)\s*=\s*["']?\s*(?:https?:)?//|url\(\s*["']?https?://""")
SECTION = re.compile(r'<section\s+id="(FR-\d{3,})"', re.I)
REVIEW = re.compile(r"^\s*[-*]?\s*(FR-\d{3,})\s*[:\-—]\s*(ok|change-requirement|reject-screen)\b", re.M | re.I)


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print("usage: mockup_check.py <feature-dir>", file=sys.stderr)
        return 2
    d = Path(argv[1])
    spec_text = chain.read(d, "spec.md")
    if spec_text is None:
        print(f"{d}/spec.md not found", file=sys.stderr)
        return 2

    reqs = chain.parse_items(spec_text, "FR")
    known = {r["id"] for r in reqs}
    ui = {r["id"] for r in reqs if r["attrs"].get("screen")}
    if not ui:
        print("mockup-check: no UI requirements (no screen:); step skipped")
        return 0

    err: list[str] = []
    warn: list[str] = []
    lock_path = d / chain.LOCK_NAME
    if not lock_path.exists():
        err.append("no spec.lock: lock the spec before building a mockup")
        lock_sha = None
    else:
        lock_sha = hashlib.sha256(lock_path.read_bytes()).hexdigest()

    m = d / "mockup"
    screens: dict[str, str] = {}
    screens_path = m / "screens.json"
    if not screens_path.exists():
        err.append("mockup/screens.json not found")
    else:
        try:
            data = json.loads(screens_path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            data = {}
            err.append(f"mockup/screens.json is not valid JSON: {exc}")
        screens = data.get("screens", {})
        if lock_sha is not None and data.get("spec_lock_sha256") != lock_sha:
            err.append("stale: mockup was built from a different spec.lock; rebuild it from the locked spec")

        for fr in sorted(ui - set(screens)):
            err.append(f"{fr}: has screen: in spec.md but no screen in mockup/screens.json")
        for fr in sorted(set(screens) - ui):
            if fr not in known:
                err.append(f"{fr}: screen in mockup/screens.json, which is not in the spec")
            else:
                err.append(f"{fr}: screen in mockup/screens.json, but its spec requirement has no screen:")

    html_path = m / "index.html"
    if not html_path.exists():
        err.append("mockup/index.html not found")
    else:
        html = html_path.read_text(encoding="utf-8")
        counts: dict[str, int] = {}
        for fr in SECTION.findall(html):
            counts[fr] = counts.get(fr, 0) + 1
        for fr in screens:
            n = counts.get(fr, 0)
            if n != 1:
                err.append(f"{fr}: expected exactly one <section id=\"{fr}\"> in index.html, found {n}")
        for fr in sorted(set(counts) - set(screens)):
            err.append(f"{fr}: <section> in index.html has no screen in mockup/screens.json (unmapped)")
        if EXTERNAL.search(html):
            err.append("index.html references an external host; the mockup must work offline")
        unspecified = html.count("data-unspecified")
        if unspecified:
            warn.append(f"{unspecified} behaviour(s) marked data-unspecified; each must be listed in review.md")

    review_path = m / "review.md"
    if not review_path.exists():
        err.append("mockup/review.md not found")
    else:
        decided = {fr: dec.lower() for fr, dec in REVIEW.findall(review_path.read_text(encoding="utf-8"))}
        for fr in sorted(screens):
            if fr not in decided:
                err.append(f"{fr}: no review decision (ok, change-requirement or reject-screen) in review.md")
        for fr in sorted(set(decided) - set(screens)):
            warn.append(f"{fr}: review decision for a screen that does not exist")

    for w in warn:
        print(f"WARN {w}")
    for e in err:
        print(f"FAIL {e}")
    print(f"mockup-check: {len(err)} blocking, {len(warn)} advisory")
    return 1 if err else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
