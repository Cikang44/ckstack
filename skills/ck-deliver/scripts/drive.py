#!/usr/bin/env python3
"""The driver loop over route.py. S1 of the ck-deliver plan.

Deterministic. It asks the router what runs next, runs it through an invoker, and asks again, until a
human is needed, the work reaches the slice loop, or nothing is making progress. The router decides
every step; this loop adds no routing rule of its own. State lives in the feature directory, so a
run is resumed by running the driver again.

Statuses:
  ask             the router needs a human answer (the question and options are in the last step)
  stop            the state cannot be trusted, or an invoker failed
  needs-human     the next skill (spec-evolution) must not run until a human approves the change
  handoff         the next skill is the slice loop (land, tasks-to-mvp); that loop is a later slice
  pending-invoke  dry run: the next skill is named and nothing was run
  no-progress     an invoked skill left the router at the same step; stopped rather than loop
  max-steps       the step cap was reached

Dry run only from the command line: the command never invokes a skill. Usage:
  drive.py --tier {1,2,3} <feature dir>
"""
import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent.parent / "prd-pipeline" / "scripts"))
import route  # noqa: E402  (the router this loop drives)

HANDOFF = {"land", "tasks-to-mvp"}   # the slice loop; the skill names change with the ck-ship rename
NEEDS_HUMAN = {"spec-evolution"}     # a delta needs approval before it runs
MAX_STEPS = 12


def result(status: str, reason: str, steps: list) -> dict:
    return {"status": status, "reason": reason, "steps": steps}


def drive(d: Path, tier, invoker=None, max_steps: int = MAX_STEPS) -> dict:
    """Run the loop. `invoker(skill, directory)` does the work; None means a dry run."""
    steps, previous = [], None
    for _ in range(max_steps):
        try:
            step = route.decide(d, tier)
        except Exception as error:
            steps.append(route.stop(f"router error: {type(error).__name__}: {error}"))
            return result("stop", steps[-1]["reason"], steps)
        steps.append(step)
        if step["action"] == "ask":
            return result("ask", step["reason"], steps)
        if step["action"] == "stop":
            return result("stop", step["reason"], steps)
        skill = step["skill"]
        if skill in NEEDS_HUMAN:
            return result("needs-human", f"{skill} needs a human to approve the change first: " + step["reason"], steps)
        if skill in HANDOFF:
            return result("handoff", f"{skill}: the slice loop takes over", steps)
        key = (skill, step["reason"])
        if key == previous:
            return result("no-progress", f"{skill} ran and the router still names it: " + step["reason"], steps)
        if invoker is None:
            return result("pending-invoke", f"next: {skill}", steps)
        previous = key
        try:
            invoker(skill, d)
        except Exception as error:
            return result("stop", f"{skill} failed: {type(error).__name__}: {error}", steps)
    return result("max-steps", f"stopped after {max_steps} steps", steps)


def main(argv: list) -> int:
    parser = argparse.ArgumentParser(description="Dry-run driver over the factory router.")
    parser.add_argument("--tier", default=None, help="1, 2 or 3, as written on the item")
    parser.add_argument("directory", type=Path)
    args = parser.parse_args(argv)
    if not args.directory.is_dir():
        print(json.dumps(result("stop", f"not a directory: {args.directory}", [])))
        return 2
    print(json.dumps(drive(args.directory, args.tier, None)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
