#!/usr/bin/env python3
"""Validate the PRD → spec → plan → tasks chain, one verb per boundary.

Each stage skill calls one verb. `trace` is the cross-artefact check that no
commercial spec toolchain ships: it builds the requirement → step → task → check
matrix and names orphans in both directions, so a requirement that nobody
implemented and a task that implements nothing are both failures.

Layout under <dir>:
  spec.md    - **FR-001** The system persists ...   + check: + Scenario:
  plan.md    - **S-001** step                       + satisfies: + files: + check:
  tasks.md   - **T-001** task                       + step: S-001 + files: + check:

Usage:
  chain.py spec  <dir>   requirements only
  chain.py plan  <dir>   plan, cross-checked against spec
  chain.py tasks <dir>   tasks, cross-checked against plan
  chain.py trace <dir>   full traceability matrix + staleness against spec.lock
  chain.py lock  <dir>   record a digest of each requirement's text (commit spec.lock)

Exit 0 clean, 1 blocking defect, 2 usage/read error.
"""
from __future__ import annotations

import hashlib
import json
import re
import sys
from pathlib import Path

ID_ITEM = re.compile(r"^\s*[-*]?\s*\*{0,2}([A-Z]{1,3}-\d{3,})\*{0,2}\s*(?:[—:-]\s*)?(.*)$")
ATTR = re.compile(r"^\s*[-*]?\s*(satisfies|files|check|step|scenario|size|disposition|owner|options|affects|study|cost|screen|decided|recommend|reason)\s*:\s*(.+)$", re.I)
# Tier-3 open decisions. Each needs a disposition: a human, a researcher call, or a study.
DEC_DISPOSITIONS = {"human", "researcher", "study"}
STUDY_ID = re.compile(r"^[A-Z][A-Z0-9]+-\d+$")  # tracker key and number, e.g. PROJ-75
COST = re.compile(r"\d+(?:\.\d+)?\s*[A-Za-z]+")  # a number and a unit, e.g. 20 calls
DEC_REF = re.compile(r"\bDEC-\d{3,}\b")
FR_REF = re.compile(r"\bFR-\d{3,}\b")
DEC_DIGEST_KEYS = ("disposition", "owner", "options", "affects", "study", "cost")
# ISO/IEC/IEEE 29148 5.2.7 names the ambiguous constructs a requirement reviewer must
# flag. These are lexical and therefore mechanical; judging whether a hit is a real
# defect is not, so they are advisory. Empirically most hits are benign: weak words were
# a defect in only ~12% of occurrences and passive voice almost never (WS7-17), which is
# why this must never block.
LEXICON = {
    "superlative": r"\b(best|fastest|slowest|highest|lowest|most|least|maximum|minimum|optimi[sz]ed|state-of-the-art)\b",
    "subjective": r"\b(easy|simple|user-friendly|intuitive|efficient|appropriate|adequate|reasonable|sufficient|robust|flexible|quick(ly)?|fast|slow|small|large|recent)\b",
    "vague-pronoun": r"\b(it|this|that|these|those)\b",
    "loophole": r"\b(if possible|if practicable|as appropriate|where possible|as needed|where necessary|as required)\b",
    "totality": r"\b(all|every|always|never|none|any)\b",
    "open-ended": r"\b(etc\.?|and so on|and/or|including but not limited to)\b",
    "shall-be-able": r"\bshould be able to\b|\bshall be able to\b",
}
LEXICON_RE = {k: re.compile(v, re.I) for k, v in LEXICON.items()}
CLARIFY = re.compile(r"\[NEEDS CLARIFICATION")
STEP_REF = re.compile(r"\bS-?\d{3,}\b")
FR_REF = re.compile(r"\bFR-\d{3,}\b")


def read(directory: Path, name: str) -> str | None:
    p = directory / name
    if not p.exists():
        return None
    return p.read_text(encoding="utf-8")


def parse_items(text: str, prefix: str, stop_at_heading: bool = False) -> list[dict]:
    """Items are a bold id line plus its indented attributes.

    A blank line ends the item only on the second consecutive blank, because a
    Scenario block sits after one blank line under the same id. A naive
    line-per-paragraph split orphaned every scenario (found by testing a correct
    spec, not by reading this code).
    """
    items: list[dict] = []
    cur: dict | None = None
    gap = 0
    for line in text.splitlines():
        m = ID_ITEM.match(line)
        if m and m.group(1).startswith(prefix):
            cur = {"id": m.group(1), "head": m.group(2), "attrs": {}, "body": []}
            items.append(cur)
            gap = 0
            continue
        # Decision items stop at the next heading. Requirement parsing does not, because
        # changing that would change existing spec.lock digests (measured on paseoc-itsaplan-migration).
        if stop_at_heading and line.lstrip().startswith("#"):
            cur = None
            gap = 0
            continue
        if cur is None:
            continue
        if line.strip() == "":
            gap += 1
            if gap > 1:
                cur = None
            continue
        gap = 0
        a = ATTR.match(line)
        if a:
            key = a.group(1).lower()
            cur["attrs"].setdefault(key, []).append(a.group(2).strip())
        cur["body"].append(line)
    for it in items:
        it["block"] = "\n".join([it["head"], *it["body"]])
    return items


def has_scenario(block: str) -> bool:
    steps = re.findall(r"^\s*[-*]?\s*(Given|When|Then)\b", block, re.I | re.M)
    kinds = {s.lower() for s in steps}
    return {"given", "then"} <= kinds or {"when", "then"} <= kinds


LOCK_NAME = "spec.lock"
LOCK_VERSION = 2
# An item defined at the left margin: it ends the requirement above it, whatever its prefix.
ITEM_START = re.compile(r"^[-*]?\s*\*\*[A-Z]{1,3}-\d{3,}\*\*")


class LockError(ValueError):
    """spec.lock exists and cannot be trusted. It is never treated as absent, and never overwritten."""


def _statement(item: dict) -> str:
    """A requirement's whole text: every line up to the next heading or item, with whitespace collapsed
    so that re-wrapping is not a change."""
    lines, fenced = [item["head"]], False
    for line in item["body"]:
        if line.lstrip().startswith("```"):
            fenced = not fenced
        elif not fenced and (re.match(r"#{1,6}\s", line) or ITEM_START.match(line)):
            break
        lines.append(line)
    return " ".join(" ".join(lines).split())


def _digest(item: dict, version: int = LOCK_VERSION) -> str:
    """Fingerprint the MEANING of an item. A requirement is its whole text. A decision is its statement
    and the attributes that define the choice, so that answering it is not a change. Version 1 locks
    recorded only a requirement's first line and check, and are still compared that way.

    Ids are deliberately excluded. chain.py can only see that FR-001 still exists;
    it cannot see that FR-001 now says something different, which is the staleness
    that actually matters after plan/tasks were written. Keeping the statement in
    the digest is what turns "traced" into "traced and unchanged".
    """
    material = "\n".join([item["head"].strip(), *sorted(c.strip() for c in item["attrs"].get("check", []))])
    if version >= 2 and not item["id"].startswith("DEC"):
        material = _statement(item)
    if item["id"].startswith("DEC"):
        material += "\n" + "\n".join(
            f"{k}={v.strip()}" for k in DEC_DIGEST_KEYS for v in sorted(item["attrs"].get(k, []))
        )
    return hashlib.sha256(material.encode("utf-8")).hexdigest()[:16]


def disposition_values(item: dict) -> list[str]:
    """Each disposition value, stripped and lower-cased, whole. The validator then requires an exact word.

    The whole value, not its first word: `human because the parser is unknown` is not a disposition.
    """
    return [v.strip().lower() for v in item["attrs"].get("disposition", []) if v.strip()]


def lock_drift(d: Path, spec: dict) -> tuple[list[str], list[str]]:
    """(changed, removed) requirement and decision ids against spec.lock. Data, not messages."""
    return _drift(read_lock(d), spec)


def _drift(lock: dict, spec: dict) -> tuple[list[str], list[str]]:
    prior = lock.get("requirements", {})
    version = lock.get("version", 1)
    items = _lockable(spec)
    changed = [it["id"] for it in items
               if prior.get(it["id"]) is not None and prior[it["id"]] != _digest(it, version)]
    removed = sorted(set(prior) - {it["id"] for it in items})
    return changed, removed


def untasked_requirements(spec: dict, plan: dict, tasks: dict) -> list[str]:
    """Requirement ids that no task reaches through a plan step. Data, not messages."""
    tasked_steps = {s for t in tasks.get("tasks", []) for s in t.get("steps", [])}
    out = []
    for r in spec.get("requirements", []):
        steps = {s["id"] for s in plan.get("steps", []) if r["id"] in s.get("satisfies", [])}
        if not (steps & tasked_steps):
            out.append(r["id"])
    return out


def _lockable(spec: dict) -> list[dict]:
    """Everything the lock records: requirement text, and each decision's disposition."""
    return list(spec.get("requirements", [])) + list(spec.get("decisions", []))


def read_lock(d: Path) -> dict:
    """The lock, {} when there is none. Raises LockError when there is one that cannot be trusted."""
    p = d / LOCK_NAME
    if not p.exists():
        return {}
    try:
        data = json.loads(p.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        raise LockError(f"spec.lock is unreadable ({error})")
    if not isinstance(data, dict):
        raise LockError("spec.lock is not a mapping")
    recorded = data.get("requirements")
    if not isinstance(recorded, dict) or not recorded:
        raise LockError("spec.lock records no requirements")
    if any(not isinstance(v, str) or not v.strip() for v in recorded.values()):
        raise LockError("spec.lock has a digest that is missing or not a string")
    if data.get("version", 1) not in (1, LOCK_VERSION):
        raise LockError(f"spec.lock has unknown version {data.get('version')!r}")
    return data


CHANGE_LOG = "changes.log"


def log_change(d: Path, changed: list[str], removed: list[str]) -> None:
    """Append one JSON line per accepted re-lock: the count of return-path events (APIPE-396).

    Commit changes.log with spec.lock. It is the only place a change is counted, so the
    change-count spike (APIPE-391) reads it rather than inferring from git history.
    """
    import datetime

    line = {
        "at": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
        "changed": changed,
        "removed": removed,
    }
    with (d / CHANGE_LOG).open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(line, sort_keys=True) + "\n")


def write_lock(d: Path, spec_items: list[dict]) -> None:
    data = {
        "note": "Generated by chain.py lock. Commit this file: it is how a changed requirement is noticed.",
        "version": LOCK_VERSION,
        "requirements": {it["id"]: _digest(it) for it in spec_items},
    }
    (d / LOCK_NAME).write_text(json.dumps(data, indent=1, sort_keys=True) + "\n", encoding="utf-8")


def cmd_spec(d: Path) -> tuple[int, list[str], list[str], dict]:
    text = read(d, "spec.md")
    if text is None:
        return 1, [f"{d}/spec.md not found"], [], {}
    reqs = parse_items(text, "FR")
    err, warn = [], []
    if not reqs:
        err.append("no FR-NNN requirements; an empty spec is not a deliverable")
    seen: dict[str, int] = {}
    for r in reqs:
        seen[r["id"]] = seen.get(r["id"], 0) + 1
        if not r["attrs"].get("check"):
            err.append(f"{r['id']}: no 'check:' (a requirement without one is a wish)")
        if not has_scenario(r["block"]):
            warn.append(f"{r['id']}: no Given/When/Then scenario")
        for c in r["attrs"].get("check", []):
            if "human-verified" in c.lower():
                warn.append(f"{r['id']}: check is human-verified (deliberate human gate)")
        hits = [name for name, rx in LEXICON_RE.items() if rx.search(r["head"])]
        if hits:
            warn.append(f"{r['id']}: ambiguous construct(s): {', '.join(hits)} (check against 29148 5.2.7)")
    for rid, n in seen.items():
        if n > 1:
            err.append(f"{rid}: defined {n} times")
    for i, line in enumerate(text.splitlines(), 1):
        if CLARIFY.search(line) and "]" not in line[line.index("[NEEDS"):]:
            err.append(f"line {i}: unclosed [NEEDS CLARIFICATION")
    if not re.search(r"^#+\s*(non-?functional|quality)", text, re.I | re.M):
        warn.append("no NFR/quality section; name the characteristics or say 'not applicable'")

    for i, line in enumerate(text.splitlines(), 1):
        if re.match(r"^\s*[-*]?\s*\*{0,2}dec-", line, re.IGNORECASE) and not re.match(r"^\s*[-*]?\s*\*{0,2}DEC-\d{3,}\b", line):
            err.append(f"line {i}: malformed decision id (use DEC-nnn with three or more digits)")
    decs = parse_items(text, "DEC", stop_at_heading=True)
    dec_ids = {d["id"] for d in decs}
    req_ids = set(seen)
    dec_seen: dict[str, int] = {}
    for d in decs:
        a = d["attrs"]
        dec_seen[d["id"]] = dec_seen.get(d["id"], 0) + 1
        values = disposition_values(d)
        if len(values) != 1:
            err.append(f"{d['id']}: exactly one disposition: line is required (found {len(values)})")
        disp = values[0] if len(values) == 1 else ""
        if disp not in DEC_DISPOSITIONS:
            err.append(f"{d['id']}: disposition must be one of human, researcher, study (got '{disp or 'none'}')")
        if not a.get("owner"):
            err.append(f"{d['id']}: no owner: (name the role that answers it)")
        options = {o.strip() for o in (a.get("options") or [""])[0].split(";") if o.strip()}
        if len(options) < 2:
            err.append(f"{d['id']}: options: needs at least two distinct options, separated by ';'")
        # An open decision is a proposal the owner answers, so it names one option and gives a reason.
        # A decided one already has its answer in decided:, and is exempt (existing specs stay valid).
        if not a.get("decided"):
            rec = (a.get("recommend") or [""])[0].strip()
            if not rec:
                err.append(f"{d['id']}: open decision has no recommend: (name one option from options:)")
            elif rec.lower() not in {o.lower() for o in options}:
                err.append(f"{d['id']}: recommend: '{rec}' is not one of the options")
            if not (a.get("reason") or [""])[0].strip():
                err.append(f"{d['id']}: open decision has no reason: (why the recommended option)")
        affects = FR_REF.findall(" ".join(a.get("affects", [])))
        if not affects:
            err.append(f"{d['id']}: no affects: FR-NNN (a decision that touches no requirement is not needed)")
        for fr in affects:
            if fr not in req_ids:
                err.append(f"{d['id']}: affects {fr}, which is not in the spec")
        if disp == "study":
            study = (a.get("study") or [""])[0]
            if not STUDY_ID.match(study):
                err.append(f"{d['id']}: disposition study needs study: <key-number, e.g. PROJ-75> (got '{study}')")
            else:
                warn.append(f"{d['id']}: study {study} is not resolved by chain.py; check it exists in the tracker")
            cost = (a.get("cost") or [""])[0]
            if not COST.search(cost):
                err.append(f"{d['id']}: disposition study needs cost: with a number and a unit (got '{cost}')")
    for did, n in dec_seen.items():
        if n > 1:
            err.append(f"{did}: defined {n} times")
    for i, line in enumerate(text.splitlines(), 1):
        if CLARIFY.search(line) and not any(ref in dec_ids for ref in DEC_REF.findall(line)):
            err.append(f"line {i}: [NEEDS CLARIFICATION] cites no open decision (add DEC-nnn from ## Open decisions)")
    return (1 if err else 0), err, warn, {"requirements": reqs, "decisions": decs}


def cmd_plan(d: Path, spec: dict) -> tuple[int, list[str], list[str], dict]:
    text = read(d, "plan.md")
    if text is None:
        return 1, [f"{d}/plan.md not found"], [], {}
    steps = parse_items(text, "S")
    err, warn = [], []
    if not steps:
        err.append("no S-NNN steps in plan.md")
    fr_ids = {r["id"] for r in spec.get("requirements", [])}
    for s in steps:
        sat = []
        for entry in s["attrs"].get("satisfies", []):
            sat += FR_REF.findall(entry)
        if not sat:
            err.append(f"{s['id']}: no 'satisfies:' — a step that answers no requirement")
        for fr in sat:
            if fr_ids and fr not in fr_ids:
                err.append(f"{s['id']}: satisfies {fr}, which is not in spec.md")
        if not s["attrs"].get("files"):
            err.append(f"{s['id']}: no 'files:' — the file set is what review scopes to")
        if not s["attrs"].get("check"):
            warn.append(f"{s['id']}: no 'check:' — the step cannot stop the loop on failure")
        s["satisfies"] = sat
    covered = {fr for s in steps for fr in s.get("satisfies", [])}
    orphan = sorted(fr_ids - covered)
    if orphan:
        err.append(f"requirements no step satisfies: {', '.join(orphan)}")
    return (1 if err else 0), err, warn, {"steps": steps}


def cmd_tasks(d: Path, plan: dict) -> tuple[int, list[str], list[str], dict]:
    text = read(d, "tasks.md")
    if text is None:
        return 1, [f"{d}/tasks.md not found"], [], {}
    tasks = parse_items(text, "T")
    err, warn = [], []
    if not tasks:
        err.append("no T-NNN tasks in tasks.md")
    step_ids = {s["id"] for s in plan.get("steps", [])}

    step_map = {s["id"]: s for s in plan.get("steps", [])}
    for t in tasks:
        refs = []
        for entry in t["attrs"].get("step", []):
            refs += [m.group(0) for m in STEP_REF.finditer(entry)]
        if not refs:
            err.append(f"{t['id']}: no 'step:' — a task that traces to nothing")
        for ref in refs:
            if step_ids and ref not in step_ids:
                err.append(f"{t['id']}: step {ref}, which is not in plan.md")
        if not t["attrs"].get("check"):
            err.append(f"{t['id']}: no 'check:' — the executor cannot tell when it is done")
        if not t["attrs"].get("files"):
            err.append(f"{t['id']}: no 'files:' — an unbounded task cannot be scoped")
        t["steps"] = refs
        if refs:
            files = set()
            for ref in refs:
                for f in step_map.get(ref, {}).get("attrs", {}).get("files", []):
                    files |= {x.strip() for x in f.split(",") if x.strip()}
            if files and t["attrs"].get("files"):
                extra = {x.strip() for f in t["attrs"]["files"] for x in f.split(",") if x.strip()} - files
                if extra:
                    warn.append(f"{t['id']}: touches files not declared by its step: {', '.join(sorted(extra))}")
    covered = {r for t in tasks for r in t.get("steps", [])}
    orphan = sorted(step_ids - covered)
    if orphan:
        err.append(f"steps with no task: {', '.join(orphan)}")
    return (1 if err else 0), err, warn, {"tasks": tasks}


def cmd_trace(d: Path) -> tuple[int, list[str], list[str], dict]:
    """The matrix nobody ships: requirement → step → task → check."""
    code_s, err_s, _, spec = cmd_spec(d)
    code_p, err_p, _, plan = cmd_plan(d, spec)
    code_t, err_t, _, tasks = cmd_tasks(d, plan)
    err = err_s + err_p + err_t
    warn: list[str] = []

    # A requirement whose text changed after the lock was taken invalidates the plan
    # steps that claim to satisfy it. Without this, trace reports 100% on a spec
    # whose meaning has moved — measured as the gap in WS8-28.
    stale: list[str] = []
    try:
        lock = read_lock(d)
    except LockError as error:
        lock = None
        err.append(f"{error}; restore it from git, or delete it and lock again")
    if lock:
        stale, removed = _drift(lock, spec)
        for gone in removed:
            err.append(f"{gone}: present in spec.lock, absent from spec.md (removed without a delta)")
        if lock.get("version", 1) < LOCK_VERSION:
            warn.append("spec.lock is version 1, which misses changes after a requirement's first line: "
                        "run `chain.py lock` to upgrade it")
    elif lock is not None:
        warn.append("no spec.lock: run `chain.py lock` and commit it, or staleness cannot be detected")

    step_map = {s["id"]: s for s in plan.get("steps", [])}
    rows = []
    for r in spec.get("requirements", []):
        fr = r["id"]
        steps = [s["id"] for s in plan.get("steps", []) if fr in s.get("satisfies", [])]
        tk = [t["id"] for t in tasks.get("tasks", []) if set(t.get("steps", [])) & set(steps)]
        human = any("human-verified" in c.lower() for c in r["attrs"].get("check", []))
        checked = any(step_map.get(s, {}).get("attrs", {}).get("check") for s in steps)
        machine = "human" if human else "yes" if checked else "no"
        rows.append((fr, ",".join(steps) or "—", ",".join(tk) or "—", machine))
        if not steps:
            err.append(f"{fr}: no plan step (backward trace broken)")
        elif not tk:
            err.append(f"{fr}: no task (forward trace broken)")
        if human:
            warn.append(f"{fr}: verified by a human, not by a machine")

    print("| Requirement | Step | Task | Machine check |")
    print("|---|---|---|---|")
    for row in rows:
        print("| " + " | ".join(row) + " |")
    if stale:
        err.append(
            "requirement text changed since spec.lock; re-plan and re-task: " + ", ".join(stale)
        )
    pct = 0 if not rows else round(100 * sum(1 for r in rows if r[1] != "—" and r[2] != "—") / len(rows))
    print(f"\n{len(rows)} requirements, {pct}% traced end to end, {len(err)} blocking")
    return (1 if err else 0), err, warn, {"rows": rows}


def main(argv: list[str]) -> int:
    if len(argv) < 3:
        print(__doc__.strip().splitlines()[0], file=sys.stderr)
        print("usage: chain.py {spec|plan|tasks|trace|lock} <dir>", file=sys.stderr)
        return 2
    verb, directory = argv[1], Path(argv[2])
    if verb not in {"spec", "plan", "tasks", "trace", "lock"}:
        print(f"unknown verb {verb}", file=sys.stderr)
        return 2
    if not directory.is_dir():
        print(f"not a directory: {directory}", file=sys.stderr)
        return 2

    if verb == "lock":
        code, err, warn, spec = cmd_spec(directory)
        if code != 0:
            print("refusing to lock a spec that does not pass `spec`", file=sys.stderr)
        else:
            # Re-locking over a changed requirement would erase the only evidence
            # that it changed. That is the failure this whole mechanism exists to
            # prevent, so require an explicit `--accept-change` to overwrite.
            try:
                prior = read_lock(directory)
            except LockError as error:
                print(f"FAIL {error}; restore it from git, or delete it and lock again")
                return 1
            changed, removed = _drift(prior, spec)
            if (changed or removed) and "--accept-change" not in argv:
                code = 1
                if changed:
                    print(f"FAIL requirement text changed since spec.lock: {', '.join(changed)}")
                if removed:
                    print(f"FAIL requirement removed since spec.lock: {', '.join(removed)}")
                print("Record the delta, re-plan the affected steps, then re-lock with "
                      "--accept-change once a human has approved.", file=sys.stderr)
            else:
                write_lock(directory, _lockable(spec))
                if prior and prior.get("version", 1) < LOCK_VERSION:
                    print(f"upgraded spec.lock from version 1 to {LOCK_VERSION}: each requirement's whole "
                          "text is now recorded. A version 1 lock could not show edits after the first line.")
                print(f"locked {len(spec.get('requirements', []))} requirements in {directory / LOCK_NAME}")
                if changed or removed:
                    log_change(directory, changed, removed)
                    print(f"accepted change to: {', '.join(changed + removed)}")
        for e in err:
            print(f"FAIL {e}")
        return code
    if verb == "spec":
        code, err, warn, _ = cmd_spec(directory)
    elif verb == "plan":
        code, err, warn, _ = cmd_plan(directory, cmd_spec(directory)[3])
    elif verb == "tasks":
        spec = cmd_spec(directory)[3]
        code, err, warn, _ = cmd_tasks(directory, cmd_plan(directory, spec)[3])
    else:
        code, err, warn, _ = cmd_trace(directory)

    for w in warn:
        print(f"WARN {w}")
    for e in err:
        print(f"FAIL {e}")
    if verb != "trace":
        print(f"{verb}: {len(err)} blocking, {len(warn)} advisory")
    return code


if __name__ == "__main__":
    sys.exit(main(sys.argv))