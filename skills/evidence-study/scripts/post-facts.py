#!/usr/bin/env python3
"""
Post ledger facts from markdown to Plane as append-only comments.

Idempotent: reads existing comments first and only posts facts whose ID is absent,
so a timeout or rate-limit retry is safe.

Fact headings supported, and the compound form is why this is a script:
    ### F12 Some claim
    ### F1.7/F1.8 Two findings in one heading
    ### S1.1 A supersession record

Usage:
    post-facts.py --ledger LEDGER.md --ledger-item <uuid> \
        [--extra WS1.md ...] [--pace 0.4]

Environment:
    PLANE_BASE, PLANE_WS, PLANE_PROJECT, PLANE_TOKEN_FILE
"""

import argparse
import html
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request

HEADING = re.compile(r"(?m)^### ((?:F|S)\d+\.\d+(?:/(?:F|S)\d+\.\d+)*)\s+(.*)$")
FACT_ID_IN_HTML = re.compile(r"<strong>((?:F|S)\d+\.\d+)</strong>")


def field(body: str, name: str) -> str:
    """Read 'Name: value' including indented continuation lines."""
    match = re.search(rf"^{name}:\s*(.*(?:\n(?:[ \t]+.*)?)*)", body, re.M)
    return match.group(1).strip() if match else ""


def parse(path: str) -> dict[str, dict]:
    text = open(path, encoding="utf-8").read()
    parts = HEADING.split(text)
    facts: dict[str, dict] = {}
    # parts = [pre, id1, rest1, id2, rest2, ...] where rest starts with the title line
    for i in range(1, len(parts), 3):
        raw_ids, rest = parts[i], parts[i + 2]
        lines = rest.split("\n")
        title = lines[0].strip()
        body = "\n".join(lines[1:])
        record = {
            "title": title,
            "grade": field(body, "Grade"),
            "sources": field(body, "Sources"),
            "why": field(body, "Why it matters") or field(body, "Relevance") or field(body, "Why"),
            "detail": field(body, "Detail"),
        }
        for fid in raw_ids.split("/"):
            facts[fid] = {"id": fid, **record}
    return facts


def esc(value: str) -> str:
    return html.escape(value or "").replace("\n", "<br/>")


def render(fact: dict) -> str:
    grade = (fact["grade"] or "").strip()
    head = grade.split("/")[0].strip()
    if head.startswith("V"):
        provenance, support = "primary", "direct"
    elif head.startswith("R"):
        provenance, support = "secondary", "partial"
    elif head.startswith("I"):
        provenance, support = "inference", "partial"
    else:
        provenance, support = "unknown", "unjudgeable"
    parts = [
        f"<p><strong>{esc(fact['id'])}</strong> {esc(fact['title'])}</p>",
        f"<p><strong>Provenance:</strong> {provenance} <strong>Support:</strong> {support}"
        f"<br/><strong>Grade (legacy):</strong> {esc(grade)}</p>",
        f"<p><strong>Sources:</strong> {esc(fact['sources'])}</p>",
        f"<p><strong>Why it matters:</strong> {esc(fact['why'])}</p>",
    ]
    if fact["detail"]:
        parts.append(f"<p><strong>Detail:</strong> {esc(fact['detail'])}</p>")
    return "".join(parts)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--ledger", required=True)
    ap.add_argument("--extra", action="append", default=[])
    ap.add_argument("--ledger-item", required=True)
    ap.add_argument("--pace", type=float, default=0.4, help="seconds between writes")
    args = ap.parse_args()

    base = os.environ.get("PLANE_BASE", "").rstrip("/")
    ws = os.environ.get("PLANE_WS", "")
    project = os.environ.get("PLANE_PROJECT", "")
    token_file = os.environ.get("PLANE_TOKEN_FILE", "")
    if not all([base, ws, project, token_file]):
        print("set PLANE_BASE / PLANE_WS / PLANE_PROJECT / PLANE_TOKEN_FILE", file=sys.stderr)
        return 2
    token = open(token_file, encoding="utf-8").read().strip()
    api = f"{base}/api/v1/workspaces/{ws}/projects/{project}"

    facts: dict[str, dict] = {}
    for path in [args.ledger, *args.extra]:
        found = parse(path)
        print(f"{path}: {len(found)} fact(s)")
        for fid, fact in found.items():
            facts.setdefault(fid, fact)  # ledger wins over workstream extracts

    def call(method: str, path: str, body=None):
        data = None if body is None else json.dumps(body).encode()
        request = urllib.request.Request(
            api + path, data=data, method=method,
            headers={"X-Api-Key": token, "Content-Type": "application/json"},
        )
        try:
            with urllib.request.urlopen(request) as response:
                raw = response.read()
                return response.status, (json.loads(raw) if raw else None)
        except urllib.error.HTTPError as error:
            return error.code, error.read()[:200]

    status, existing = call("GET", f"/work-items/{args.ledger_item}/comments/?per_page=200")
    if status != 200:
        print(f"cannot list comments: {status} {existing}", file=sys.stderr)
        return 2
    rows = existing["results"] if isinstance(existing, dict) else existing
    have = set()
    for row in rows:
        match = FACT_ID_IN_HTML.search(row.get("comment_html") or "")
        if match:
            have.add(match.group(1))
    print(f"already on ledger: {len(have)}; to post: {len(set(facts) - have)}")

    posted, failed = [], []
    for fid in sorted(set(facts) - have):
        status, body = call(
            "POST", f"/work-items/{args.ledger_item}/comments/",
            {"comment_html": render(facts[fid])},
        )
        if status == 201:
            posted.append(fid)
        else:
            failed.append((fid, status, body))
            if status == 429:
                print("rate limited; back off 60s and re-run (this script is idempotent)",
                      file=sys.stderr)
                break
        time.sleep(args.pace)

    print(f"posted {len(posted)}; failed {len(failed)}")
    for row in failed:
        print("  FAIL", row, file=sys.stderr)
    return 0 if not failed else 1


if __name__ == "__main__":
    raise SystemExit(main())