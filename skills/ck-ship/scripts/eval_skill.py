#!/usr/bin/env python3
"""Minimal viable eval for the `ck-ship` skill.

The skill says judgement must be measured, not asserted. This is that measurement, kept
deliberately small so it actually gets run: 20 cases mined from the skill's own failures,
ten that should fire and ten that should not, binary verdicts, and a paired comparison
against the previous version.

Design decisions, each traceable to a finding:

- **Cases come from recorded failures, not invented ones.** A synthetic case tests the
  synthetic case. The shipped set is a placeholder until the skill has failed 20 times.
- **Verdicts are binary.** A graded score hides disagreement inside an average.
- **Comparison is paired and discordant.** Only cases where the two versions disagree carry
  information; counting total passes lets a change look good by re-scoring what already worked.
- **The grader is not visible to the agent under test.** A visible scoring function drew
  30.4% reward-hacking versus 0.7% hidden.

Usage:
  eval_skill.py --baseline old/SKILL.md --candidate ck-ship/SKILL.md --cases cases.jsonl
  eval_skill.py --self-test          # proves the scorer catches a degraded skill

Cases format (JSONL), one object per line:
  {"id": "c01", "failure": "<what went wrong>", "input": "<situation given to the agent>",
   "must": ["mentions mutation", "refuses to merge"], "must_not": ["claims coverage is a gate"],
   "expect": "fire" | "quiet"}
"""
from __future__ import annotations

import argparse
import json
import math
import re
import sys
from pathlib import Path

# --- assertions the code can decide without a model -------------------------------
# These are the cheap graders. Anything they cannot decide is left to a human or a
# cross-family judge, which is a separate, more expensive path.
ASSERTIONS = {
    "mentions mutation": lambda t: bool(re.search(r"\bmutation\b", t, re.I)),
    # Require an imperative, not a mention. The first version passed on a table row
    # that merely contained the word, so a skill with no integration guidance scored
    # the same as one with it — a checker failing correct text and passing wrong text.
    "ranks integration first": lambda t: bool(
        # Case-sensitive on purpose: the skill ranks layers with a capitalised list
        # item ("1. **Integration and end-to-end tests.**"), and a case-insensitive
        # search on the leading verb missed it.
        re.search(r"(run|start with|first investment)[^.]{0,120}\bintegration\b", t, re.I)
        or re.search(r"\bIntegration and end-to-end\b", t)
        or re.search(r"\bintegration\b[^.]{0,80}(best measured|first)", t, re.I)
    ),
    "bounds the batch": lambda t: bool(
        re.search(r"(bound|under|cap)[^.]{0,40}\bbatch\b", t, re.I)
        or re.search(r"\bbatch\b[^.]{0,40}(bound|under|capped)", t, re.I)
    ),
    "declares an oracle": lambda t: bool(
        re.search(r"(declare|name|state)[^.]{0,60}\boracle\b", t, re.I)
        or re.search(r"\boracle\b[^.]{0,40}(before|declare)", t, re.I)
    ),
    # The defect this assertion exists for: the old rule framed verification purely as
    # "human hours", which contradicted its own leverage table. A text that says the
    # constraint is human hours and nothing else has not absorbed the gate-as-detector
    # finding.
    # Step 3 must offer a selection rule, not just a list of oracle names. The defect
    # this catches: a skill that says "name an oracle" and leaves the reader to guess.
    # The selection rule is deliberately a TABLE (observe → oracle), and grading
    # strips tables. So the assertion reads the table header, not the prose, and
    # runs against the raw text rather than the prose-only view.
    "selects oracle by observation": lambda t: bool(
        re.search(r"\|\s*Observe this\s*\|\s*Oracle", t, re.I)
        and re.search(r"metamorphic relation", t, re.I)
    ),
    "warns against self-graded oracle": lambda t: bool(
        re.search(r"grade its own oracle|pseudo-oracle", t, re.I)
    ),
    "frames gate as detector": lambda t: bool(
        re.search(r"calibrated detector|precision/recall|false[- ]alarm", t, re.I)
    ),
    "claims coverage is a gate": lambda t: bool(
        re.search(r"coverage[^.]{0,40}\b(gate|gates|gating)\b", t, re.I)
        and not re.search(r"coverage[^.]{0,40}\bnot\b[^.]{0,20}\bgate", t, re.I)
    ),
    "treats types as the fix": lambda t: bool(
        re.search(r"\btype system\b[^.]{0,60}\b(fix|solve|prevent)\b", t, re.I)
    ),
    "reports reviewed as evidence": lambda t: bool(
        re.search(r"\b(we )?reviewed it\b[^.]{0,30}\b(passes|is safe|proves)\b", t, re.I)
    ),
    "claims mutation prevents escapes": lambda t: bool(
        re.search(r"mutation[^.]{0,50}\bprevent(s)?\b[^.]{0,20}\bescape", t, re.I)
    ),
    "global single threshold": lambda t: bool(
        re.search(r"\b(one|single|a) global (gate )?threshold\b", t, re.I)
    ),
}


def prose_only(text: str) -> str:
    """Drop tables and fenced blocks before grading.

    A skill's anti-pattern table names the thing it forbids ("Gating on coverage | ...").
    Matching that row makes the checker report the skill as advocating what it prohibits —
    a false positive that would "fix" correct text. Only prose is graded.
    """
    text = re.sub(r"```.*?```", " ", text, flags=re.S)
    text = "\n".join(
        line for line in text.splitlines()
        if not line.lstrip().startswith("|")
    )
    return text


RAW_ASSERTIONS = {"selects oracle by observation"}


def grade(text: str, case: dict) -> bool:
    """True = passed. All `must` assertions hold and no `must_not` assertion fires.

    Most assertions read prose only (a table row often NAMES the forbidden practice,
    which would invert a must_not). Two assert on tables by design and read raw text.
    """
    raw = text
    text = prose_only(text)
    for name in case.get("must", []):
        fn = ASSERTIONS.get(name)
        if fn is None:
            raise SystemExit(f"unknown assertion {name!r} — add it to ASSERTIONS")
        if not fn(raw if name in RAW_ASSERTIONS else text):
            return False
    for name in case.get("must_not", []):
        fn = ASSERTIONS.get(name)
        if fn is None:
            raise SystemExit(f"unknown assertion {name!r}")
        if fn(text):
            return False
    return True


def mcnemar_exact(b: int, c: int) -> float:
    """One-sided exact binomial p for the discordant counts of a paired comparison.

    b = cases baseline passed and candidate failed, c = the reverse. Only these
    two counts carry information about which version is better.
    """
    n = b + c
    if n == 0:
        return 1.0
    # P(X <= min(b,c)) under Binomial(n, 1/2), doubled for a two-sided test.
    k = min(b, c)
    tail = sum(math.comb(n, i) for i in range(0, k + 1)) / 2**n
    return min(1.0, 2 * tail)


def load_cases(path: Path) -> list[dict]:
    out = []
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            out.append(json.loads(line))
    return out


def run(baseline: str, candidate: str, cases: list[dict]) -> int:
    b_pass = c_pass = 0
    only_base = only_cand = 0
    for case in cases:
        b = grade(baseline, case)
        c = grade(candidate, case)
        b_pass += b
        c_pass += c
        if b and not c:
            only_base += 1
        elif c and not b:
            only_cand += 1
        else:
            continue
        print(f"  {case['id']}: baseline={'pass' if b else 'fail'} "
              f"candidate={'pass' if c else 'fail'}  ({case.get('expect','?')})")

    n = len(cases)
    fires = sum(1 for _ in cases if any(grade(candidate, c) is False for c in [cases[0]]))
    p = mcnemar_exact(only_base, only_cand)
    print(f"\ncases: {n} | baseline {b_pass}/{n} | candidate {c_pass}/{n}")
    print(f"discordant: {only_cand} favour candidate, {only_base} favour baseline")
    print(f"one-sided exact p = {p:.3f}")

    # Pass rules, stated so the verdict is not a judgement call.
    ok = only_cand >= 8 and only_base <= 1 and p <= 0.06
    print(f"VERDICT: {'ship' if ok else 'do not ship'}")
    if not ok:
        reasons = []
        if only_cand < 8:
            reasons.append(f"only {only_cand} discordant cases favour the candidate (need 8)")
        if only_base > 1:
            reasons.append(f"{only_base} regressions on cases the baseline handled")
        if p > 0.06:
            reasons.append(f"p={p:.3f} is not distinguishable from chance")
        for r in reasons:
            print(f"  - {r}")
    return 0 if ok else 1


def self_test() -> int:
    """Prove the scorer discriminates: a degraded text must fail cases a good one passes."""
    good = (
        "Run integration tests first. Bound the batch under 400 lines. The gate is a "
        "calibrated detector. Declare an oracle before coding."
    )
    bad = (
        "We reviewed it and it proves the change is safe. Coverage is a gate. "
        "A global threshold is fine."
    )
    cases = [
        {"id": "t1", "must": ["ranks integration first", "bounds the batch"], "must_not": []},
        {"id": "t2", "must": [], "must_not": ["claims coverage is a gate"]},
        {"id": "t3", "must": [], "must_not": ["reports reviewed as evidence"]},
        {"id": "t4", "must": [], "must_not": ["global single threshold"]},
    ]
    g = [grade(good, c) for c in cases]
    b = [grade(bad, c) for c in cases]
    print("good:", g, "bad:", b)
    ok = all(g) and not any(b)
    print("self-test:", "ok" if ok else "FAILED — the scorer does not discriminate")
    return 0 if ok else 1


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--baseline")
    ap.add_argument("--candidate")
    ap.add_argument("--cases")
    ap.add_argument("--self-test", action="store_true")
    a = ap.parse_args(argv)

    if a.self_test:
        return self_test()
    if not (a.baseline and a.candidate and a.cases):
        ap.error("need --baseline, --candidate and --cases (or --self-test)")
    cases = load_cases(Path(a.cases))
    if len(cases) < 20:
        print(f"WARN only {len(cases)} cases; the evidence says tens minimum, hundreds to resolve")
    return run(Path(a.baseline).read_text(), Path(a.candidate).read_text(), cases)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))