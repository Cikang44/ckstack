#!/usr/bin/env bash
# Oracle: every measured number in ck-ship and review-code cites a source that has a URL and a quote, claims that did
# not survive the source check stay out, and the three largest skills keep rationale and history in references/.
set -u
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2
python3 -I - <<'PY'
import io, re, sys
sys.stdout.reconfigure(encoding="utf-8")

fails = []
def read(p):
    try:
        return io.open(p, encoding="utf-8").read()
    except OSError:
        fails.append("missing file: " + p)
        return ""

# A measured number: a percentage, a multiplier, a ratio or a thousands-grouped count.
STAT = re.compile(r"\d(\.\d+)?\s?%|\d(\.\d+)?×|\b\d+x\b|\b\d{1,3}:\d{1,3}\b|\b\d{1,3},\d{3}\b|\b\d\.\d{2}\b")
# Numbers that are this repo's own rules or plain arithmetic, not measurements.
RULES = ["≥90% agreement", "a 25% audit", "1% rate at 95% confidence", "not at 90% precision"]

def units(text):
    """A table row, a list item or a paragraph, outside the front matter and code fences."""
    text = re.sub(r"\A---\n.*?\n---\n", "", text, flags=re.S)
    text = re.sub(r"```.*?```", "", text, flags=re.S)
    out, cur = [], []
    for line in text.split("\n"):
        if line.startswith("|") or re.match(r"\s*([-*]|\d+\.) ", line) or not line.strip() or line.startswith("#"):
            if cur:
                out.append(" ".join(cur))
            cur = []
            if line.startswith("|"):
                out.append(line)
            elif line.strip() and not line.startswith("#"):
                cur = [line]
        else:
            cur.append(line)
    if cur:
        out.append(" ".join(cur))
    return out

for skill, prefix in (("ck-ship", "S"), ("review-code", "R")):
    body = read("skills/%s/SKILL.md" % skill)
    refs = read("skills/%s/references/evidence.md" % skill)
    entries = {}
    for m in re.finditer(r"^\*\*(%s\d+)\*\*.*?(?=^\*\*%s\d+\*\*|^## |\Z)" % (prefix, prefix), refs, flags=re.M | re.S):
        entries[m.group(1)] = m.group(0)
    for key, entry in entries.items():
        if not re.search(r"^- \*\*Sources:\*\* https?://\S+", entry, flags=re.M):
            fails.append("%s: %s has no source URL" % (skill, key))
        if not re.search(r'^- \*\*Quote:\*\* ".{10,}"', entry, flags=re.M):
            fails.append("%s: %s has no quote" % (skill, key))
    why = read("skills/ck-ship/references/rationale.md") if skill == "ck-ship" else ""
    used = set(re.findall(r"\[(%s\d+)\]" % prefix, body + why))
    for key in sorted(used - set(entries)):
        fails.append("%s: cites %s, which references/evidence.md does not have" % (skill, key))
    for key in sorted(set(entries) - used):
        fails.append("%s: %s is in references/evidence.md and nothing cites it" % (skill, key))
    for unit in units(body) + units(why):
        bare = unit
        for rule in RULES:
            bare = bare.replace(rule, "")
        if STAT.search(bare) and not re.search(r"\[%s\d+\]" % prefix, unit):
            fails.append("%s: a number with no source: %s" % (skill, unit.strip()[:110]))
    if "references/evidence.md" not in body:
        fails.append("%s: does not say where its sources are" % skill)

# Claims the source check did not support.
GONE = {
    "ck-ship": ["integration tests first", "carries exactly these", "canonical advocate", "4.9", "three incompatible",
                "floor-limited", "1T CPU", "the skill was called land before"],
    "review-code": ["108-participant", "0.57", "46.2 → 46.9", "became outdated", "single most-cited", "same-vendor"],
}
for skill, phrases in GONE.items():
    body = read("skills/%s/SKILL.md" % skill)
    for phrase in phrases:
        if phrase in body:
            fails.append("%s: still says %r" % (skill, phrase))

for skill, cap in (("ck-ship", 2700), ("review-code", 1700), ("evidence-study", 4300)):
    words = len(read("skills/%s/SKILL.md" % skill).split())
    if words > cap:
        fails.append("%s: %d words, the limit is %d" % (skill, words, cap))

study = read("skills/evidence-study/SKILL.md")
if "references/synthesis.md" not in study:
    fails.append("evidence-study: does not point at references/synthesis.md")

if fails:
    for f in fails:
        print("FAIL " + f)
    print("test-sourced-claims: %d FAILED" % len(fails))
    sys.exit(1)
print("test-sourced-claims: all checks passed")
PY
