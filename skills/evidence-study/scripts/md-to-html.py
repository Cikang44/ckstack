#!/usr/bin/env python3
"""
Minimal Markdown -> HTML for Plane work-item bodies.

Handles what the reports actually use: headings, paragraphs, bullet lists, numbered
lists, fenced code, pipe tables (rendered as one paragraph per row), bold, inline code.
Deliberately not a Markdown implementation — Plane's editor wants simple HTML and
rejects nothing, so fidelity beyond this is wasted work.

Usage:
    md-to-html.py REPORT.md > out.html
"""

import html
import re
import sys


def inline(text: str) -> str:
    out = html.escape(text)
    out = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", out)
    out = re.sub(r"(?<!\*)\*([^*]+)\*(?!\*)", r"<em>\1</em>", out)
    out = re.sub(r"`(.+?)`", r"<code>\1</code>", out)
    out = re.sub(r"\[(.+?)\]\((.+?)\)", r'<a href="\2">\1</a>', out)
    return out


def convert(md: str) -> str:
    out: list[str] = []
    in_code = False
    in_ul = False
    in_ol = False

    def close_lists() -> None:
        nonlocal in_ul, in_ol
        if in_ul:
            out.append("</ul>")
            in_ul = False
        if in_ol:
            out.append("</ol>")
            in_ol = False

    for line in md.split("\n"):
        stripped = line.strip()

        if stripped.startswith("```"):
            close_lists()
            out.append("<pre><code>" if not in_code else "</code></pre>")
            in_code = not in_code
            continue
        if in_code:
            out.append(html.escape(line))
            continue

        if not stripped:
            close_lists()
            continue

        heading = re.match(r"^(#{1,6})\s+(.*)$", stripped)
        if heading:
            close_lists()
            level = len(heading.group(1))
            out.append(f"<h{level}>{inline(heading.group(2))}</h{level}>")
            continue

        # Table: emit as paragraphs; the separator row is dropped.
        if stripped.startswith("|"):
            if set(stripped.replace("|", "").strip()) <= set("-: "):
                continue
            cells = [c.strip() for c in stripped.strip("|").split("|")]
            out.append("<p>" + " &middot; ".join(inline(c) for c in cells) + "</p>")
            continue

        bullet = re.match(r"^[-*]\s+(.*)$", stripped)
        if bullet:
            if not in_ul:
                close_lists()
                out.append("<ul>")
                in_ul = True
            out.append(f"<li>{inline(bullet.group(1))}</li>")
            continue

        numbered = re.match(r"^\d+\.\s+(.*)$", stripped)
        if numbered:
            if not in_ol:
                close_lists()
                out.append("<ol>")
                in_ol = True
            out.append(f"<li>{inline(numbered.group(1))}</li>")
            continue

        close_lists()
        out.append(f"<p>{inline(stripped)}</p>")

    close_lists()
    return "\n".join(out)


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: md-to-html.py FILE.md > out.html", file=sys.stderr)
        return 2
    with open(sys.argv[1], encoding="utf-8") as handle:
        sys.stdout.write(convert(handle.read()))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())