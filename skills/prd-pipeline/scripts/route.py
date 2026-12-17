#!/usr/bin/env python3
"""Choose the next factory skill for a tier and a feature directory. FR-101.

Deterministic: no model judgement. For the artefact gates it calls chain.py's own checks. It adds
routing rules of its own that are not gates (the
factory-router skill lists them). It prints one JSON object:

  {"action": "invoke" | "ask" | "stop", "skill": name or null, "reason": str,
   "question": str or null, "options": [str]}

It never invokes anything itself. A conductor or a human acts on the answer. It never names a
study skill as an invocation: a study disposition is always an ask, so a human commissions it.

Usage: route.py --tier {1,2,3} <feature dir>
"""
import argparse
import re
import traceback
import contextlib
import io
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import chain  # noqa: E402  (same directory; its checks are the gate this router routes to)


def quiet(check, *args):
    """Run a chain.py check without its own printing: stdout must carry only this router's JSON."""
    with contextlib.redirect_stdout(io.StringIO()):
        return check(*args)


def invoke(skill: str, reason: str) -> dict:
    return {"action": "invoke", "skill": skill, "reason": reason, "question": None, "options": []}


def ask(question: str, reason: str, options: list[str]) -> dict:
    return {"action": "ask", "skill": None, "reason": reason, "question": question, "options": options}


def stop(reason: str) -> dict:
    return {"action": "stop", "skill": None, "reason": reason, "question": None, "options": []}


STUDY_NOUN = re.compile(r"\bstud(?:y|ies)\b", re.IGNORECASE)
STUDY_ACK = re.compile(r"study-ack:", re.IGNORECASE)


def study_line(text: str):
    """The first spec line that mentions a study, in any form. Fails closed: a study request asks.

    Every written form of a study request contains the word, so matching it covers inline, bold,
    backticked, heading, table-row, malformed-id, lowercase and wrapped forms alike. A line a human has
    reviewed and found not to be a request carries a `study-ack:` marker, which is recorded in the spec
    itself, so the clearance survives across runs and is auditable.
    """
    lines = text.splitlines()
    exempt = decided_lines(lines)
    for number, line in enumerate(lines):
        if number in exempt:
            continue
        if STUDY_NOUN.search(line) and not STUDY_ACK.search(line):
            return line.strip()
    return None


DEC_HEAD = re.compile(r"^\s*[-*]?\s*\**DEC-\d+\**", re.IGNORECASE)
DECIDED = re.compile(r"^\s*[-*]?\s*decided\s*:\s*\S", re.IGNORECASE)
BLOCK_END = re.compile(r"^\s*(?:#|[-*]\s+\**(?:FR|NFR|DEC|S|T)-\d)", re.IGNORECASE)


def decided_lines(lines: list) -> set:
    """Line numbers of decision blocks that already carry a `decided:` answer.

    A decided decision is not a request to commission anything: its answer is recorded, and any study it
    named has already run, so its lines are not scanned. An open decision is never exempt, so a study
    disposition that is still open keeps asking.
    """
    exempt, i = set(), 0
    while i < len(lines):
        if DEC_HEAD.match(lines[i]):
            j = i + 1
            while j < len(lines) and not BLOCK_END.match(lines[j]):
                j += 1
            block = set(range(i, j))
            if any(DECIDED.match(lines[k]) for k in block):
                exempt |= block
            i = j
        else:
            i += 1
    return exempt


def ask_study(line: str) -> dict:
    return ask("Is this line a request to commission an evidence study?\n" + line,
               "A study spends money and time, so a human decides. The router invokes no study.",
               ["commission the study (a human starts it)",
                "answer it another way",
                "not a request: add `study-ack:` to the line to clear it"])


# The files the router reads. Each must be a regular file, or absent.
READ_FILES = ("spec.md", "plan.md", "tasks.md", chain.LOCK_NAME)


def unreadable_file(d: Path) -> str | None:
    """None when every file the router reads is absent or a regular file; otherwise why one cannot be read.

    A FIFO or device blocks on read, so it would hang the router. A dangling symlink looks absent, so it
    would route as if the artefact were missing. Both stop, and neither is guessed at.
    """
    for name in READ_FILES:
        path = d / name
        if path.is_symlink() and not path.exists():
            return f"{name} is a dangling symlink"
        if path.exists() and not path.is_file():
            return f"{name} is not a regular file"
    return None


def lock_problem(d: Path) -> str | None:
    """None when there is no lock or it is well formed; otherwise why it cannot be trusted."""
    path = d / chain.LOCK_NAME
    if not path.exists():
        return None
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        return f"spec.lock is unreadable ({error})"
    if not isinstance(data, dict):
        return "spec.lock is not a mapping"
    recorded = data.get("requirements")
    if not isinstance(recorded, dict) or not recorded:
        return "spec.lock records no requirements"
    if any(not isinstance(v, str) or not v.strip() for v in recorded.values()):
        return "spec.lock has a digest that is missing or not a string"
    return None


def decide(d: Path, tier: str | None) -> dict:
    """Choose the next skill. No branch invokes a study skill; every study request asks.

    Order (current behaviour; the owner has not confirmed the precedence):
      1. a file the router reads that is a dangling link or not a regular file stops, at any tier;
      2. a lock that cannot be trusted stops, at any tier;
      3. a line that mentions a study asks, at any tier, whether or not the spec validates;
      4. the tier is asked for if it is not declared;
      5. tier 1 and 2 go to ck-ship;
      6. tier 3 follows the artefacts: the chain's own gates in order.
    Drift (a changed or removed locked requirement) goes to spec-evolution at every tier, before any skill.
    Precedence between a study ask and drift: the study ask comes first, because an ask invokes nothing
    and the drift remains after the human answers.
    """
    problem = unreadable_file(d)
    if problem is not None:
        return stop(problem + "; repair it before routing")
    problem = lock_problem(d)
    if problem is not None:
        return stop(problem + "; repair it or re-lock before routing")

    try:
        text = chain.read(d, "spec.md") if (d / "spec.md").exists() else None
    except (OSError, UnicodeDecodeError) as error:
        return stop(f"spec.md is not readable text ({type(error).__name__}); fix the file before routing")
    if text is not None:
        flagged = study_line(text)
        if flagged is not None:
            return ask_study(flagged)

    # A locked spec is held to its lock at every tier: a lock with no spec stops, and drift goes to a delta
    # before any tier's skill is chosen. Only the tier-3 chain uses the parsed spec afterwards.
    locked = (d / chain.LOCK_NAME).exists()
    code_s, err_s, _, spec = (1, [], [], {}) if text is None else quiet(chain.cmd_spec, d)
    if locked and text is None:
        return stop("spec.lock exists but spec.md is missing; restore the spec or re-lock before routing")
    if locked and not spec.get("requirements") and text is not None:
        # A spec that parses to no requirements would look like every locked requirement was removed.
        # That is not a delta; it is a spec that cannot be read. Stop and say so.
        return stop("spec.md parses to no requirements while spec.lock records some; restore the spec before routing")
    if locked:
        changed, removed = chain.lock_drift(d, spec)
        if changed or removed:
            return invoke("spec-evolution", f"locked requirements changed or were removed: {', '.join(changed + removed)}")

    if tier not in {"1", "2", "3"}:
        return ask("Which tier is this?",
                   "The tier decides the ceremony and must be written on the item before work starts.",
                   ["1 continuous", "2 batched", "3 staged"])
    if tier in {"1", "2"}:
        return invoke("ck-ship", f"tier {tier}: ck-ship runs the whole loop")

    # Tier 3: the phase is read from the artefacts, in the order the chain runs.
    if text is None:
        if (d / "prd.md").exists():
            return invoke("prd-to-spec", "a PRD is present and there is no spec yet")
        return invoke("prd-authoring", "there is no PRD or spec yet")

    if code_s != 0:
        return invoke("prd-to-spec", "spec fails `chain.py spec`: " + "; ".join(err_s))

    if not locked:
        return ask("Approve the requirement list and the open decisions, then lock them?",
                   "The approver sees the requirements and the open decisions; locking records the approved text.",
                   ["approve and lock", "revise the spec"])

    if not (d / "plan.md").exists():
        return invoke("spec-to-plan", "the spec is locked and there is no plan yet")
    code_p, err_p, _, plan = quiet(chain.cmd_plan, d, spec)
    if code_p != 0:
        return invoke("spec-to-plan", "plan fails `chain.py plan`: " + "; ".join(err_p))

    if not (d / "tasks.md").exists():
        return invoke("plan-to-tasks", "the plan is valid and there are no tasks yet")
    code_t, err_t, _, tasks = quiet(chain.cmd_tasks, d, plan)
    if code_t != 0:
        return invoke("plan-to-tasks", "tasks fail `chain.py tasks`: " + "; ".join(err_t))

    untasked = chain.untasked_requirements(spec, plan, tasks)
    if untasked:
        return invoke("plan-to-tasks", "requirements with no task: " + ", ".join(untasked))

    code, err, _, _ = quiet(chain.cmd_trace, d)
    if code != 0:
        return stop("trace fails and no route applies: " + "; ".join(err))
    return invoke("tasks-to-mvp", "every requirement traces to a task; execute the next task")


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Choose the next factory skill (FR-101).")
    parser.add_argument("--tier", default=None, help="1, 2 or 3, as written on the item")
    parser.add_argument("directory", type=Path)
    args = parser.parse_args(argv)
    if not args.directory.is_dir():
        print(json.dumps(stop(f"not a directory: {args.directory}")))
        return 2
    try:
        result = decide(args.directory, args.tier)
        exit_code = 0
    except Exception as error:
        # Still one JSON object for the caller, but a defect is not hidden: the traceback goes to stderr and the exit is non-zero.
        traceback.print_exc()
        result = stop(f"router error, not an artefact decision: {type(error).__name__}: {error}")
        exit_code = 2
    print(json.dumps(result))
    return exit_code


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
