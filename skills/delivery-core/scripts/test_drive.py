#!/usr/bin/env python3
"""Oracle for S1 of the delivery-core plan: the driver loop over route.py, dry run.

Each check names a state of a feature directory and the sequence the driver must produce. A stub
invoker stands in for the stage skills: it writes the artefact the real skill would write, and
records what it was asked to run. Exits 0 only if every check holds.
"""
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent.parent / "prd-pipeline" / "scripts"))
import chain  # noqa: E402
import drive  # noqa: E402

SPEC = """# Spec — Fixture

## Functional requirements

- **FR-001** The system SHALL persist the theme choice per account.
  - check: `npm test -- theme.persistence`
  - Scenario: persistence
    - Given a signed-in user who chose dark
    - When they sign in from a new device
    - Then the interface renders dark

## Non-functional requirements

### Maintainability

Not applicable: fixture.
"""
PLAN = """# Plan

- **S-001** Persist the preference.
  - satisfies: FR-001
  - files: src/prefs.ts
  - check: `npm test -- theme.persistence`
"""
TASKS = """# Tasks

- **T-001** Write the preference.
  - step: S-001
  - files: src/prefs.ts
  - check: `npm test -- theme.persistence`
"""

failures = 0


def check(name, ok, detail=""):
    global failures
    if ok:
        print(f"ok   {name}")
    else:
        failures += 1
        print(f"FAIL {name} {detail}")


class Stub:
    """Writes the artefact each stage skill would write. Records every skill it is asked to run."""

    def __init__(self):
        self.calls = []

    def __call__(self, skill, d):
        self.calls.append(skill)
        writes = {"prd-authoring": ("prd.md", "# PRD\n"), "prd-to-spec": ("spec.md", SPEC),
                  "spec-to-plan": ("plan.md", PLAN), "plan-to-tasks": ("tasks.md", TASKS)}
        if skill in writes:
            name, text = writes[skill]
            (d / name).write_text(text, encoding="utf-8")


def fresh(root, name, **files):
    d = Path(root) / name
    d.mkdir()
    for fname, text in files.items():
        (d / fname.replace("_", ".")).write_text(text, encoding="utf-8")
    return d


def skills(result):
    return [s["skill"] for s in result["steps"] if s["action"] == "invoke"]


def snapshot(d):
    return sorted((p.name, p.read_bytes()) for p in d.iterdir())


with tempfile.TemporaryDirectory() as root:
    # 1. A walk from nothing, as far as the first human decision.
    d = fresh(root, "walk")
    stub = Stub()
    r = drive.drive(d, "3", stub)
    check("tier 3 from nothing: authoring, then spec, then an ask to approve the lock",
          stub.calls == ["prd-authoring", "prd-to-spec"] and r["status"] == "ask", f"{stub.calls} {r['status']}")
    check("the ask carries a question and options", bool(r["steps"][-1]["question"]) and bool(r["steps"][-1]["options"]))

    # 2. The human answers (locks), and the driver resumes from the artefacts alone.
    chain.write_lock(d, chain._lockable(chain.cmd_spec(d)[3]))
    stub2 = Stub()
    r = drive.drive(d, "3", stub2)
    check("resume after the lock: plan, then tasks, then a handoff to the slice loop",
          stub2.calls == ["spec-to-plan", "plan-to-tasks"] and r["status"] == "handoff"
          and r["steps"][-1]["skill"] == "tasks-to-mvp", f"{stub2.calls} {r['status']}")

    # 3. Dry run: nothing is invoked and nothing is written.
    d = fresh(root, "dry")
    before = snapshot(d)
    r = drive.drive(d, "3", None)
    check("dry run names the next skill and stops", r["status"] == "pending-invoke" and skills(r) == ["prd-authoring"], str(r["status"]))
    check("dry run writes nothing", snapshot(d) == before)
    check("dry run is deterministic", drive.drive(d, "3", None) == r)

    # 4. Tier 1 and 2 hand off to the slice loop at once.
    d = fresh(root, "tier1", spec_md=SPEC)
    stub = Stub()
    r = drive.drive(d, "1", stub)
    check("tier 1 hands off to the slice loop without invoking anything", r["status"] == "handoff" and stub.calls == [], f"{r['status']} {stub.calls}")

    # 5. An undeclared tier is an ask, never a guess.
    d = fresh(root, "notier", spec_md=SPEC)
    stub = Stub()
    r = drive.drive(d, None, stub)
    check("an undeclared tier asks and invokes nothing", r["status"] == "ask" and stub.calls == [])

    # 6. A stop from the router ends the run and invokes nothing.
    d = fresh(root, "badlock", spec_md=SPEC, spec_lock="[1, 2]")
    stub = Stub()
    r = drive.drive(d, "3", stub)
    check("an untrusted lock ends the run as a stop", r["status"] == "stop" and stub.calls == [])

    # 7. A study request is an ask; the driver never runs a study skill.
    d = fresh(root, "study", spec_md=SPEC.replace("per account.", "per account.\n\n- **FR-009** Run a study comparing the parsers."))
    stub = Stub()
    r = drive.drive(d, "3", stub)
    check("a study request asks and runs no skill", r["status"] == "ask" and stub.calls == [])

    # 8. Drift on a locked requirement needs a human before the delta runs.
    d = fresh(root, "drift", spec_md=SPEC)
    chain.write_lock(d, chain._lockable(chain.cmd_spec(d)[3]))
    (d / "spec.md").write_text(SPEC.replace("per account", "globally"), encoding="utf-8")
    stub = Stub()
    r = drive.drive(d, "3", stub)
    check("drift ends the run as needs-human, without running the delta",
          r["status"] == "needs-human" and r["steps"][-1]["skill"] == "spec-evolution" and stub.calls == [], f"{r['status']} {stub.calls}")

    # 9. An invoker that changes nothing cannot loop the driver.
    d = fresh(root, "noprogress")
    calls = []
    r = drive.drive(d, "3", lambda s, p: calls.append(s))
    check("an invoker that changes nothing ends as no-progress after one call", r["status"] == "no-progress" and calls == ["prd-authoring"], f"{r['status']} {calls}")

    # 10. The step cap ends a run that keeps progressing.
    d = fresh(root, "cap")
    r = drive.drive(d, "3", Stub(), max_steps=1)
    check("the step cap ends the run as max-steps", r["status"] == "max-steps", r["status"])

    # 11. A failing invoker is a stop, not a crash.
    d = fresh(root, "boom")
    def boom(skill, p):
        raise RuntimeError("worker died")
    r = drive.drive(d, "3", boom)
    check("an invoker that raises ends the run as a stop with the reason", r["status"] == "stop" and "worker died" in r["reason"], str(r))

    # 12. The command line: dry run, one JSON object, exit 0 for a normal outcome.
    d = fresh(root, "cli")
    p = subprocess.run([sys.executable, "-I", str(HERE / "drive.py"), "--tier", "3", str(d)], capture_output=True, text=True, timeout=60)
    try:
        out = json.loads(p.stdout)
    except ValueError:
        out = {}
    check("the command prints one JSON object and exits 0", p.returncode == 0 and out.get("status") == "pending-invoke", f"{p.returncode} {p.stdout[:120]} {p.stderr[:120]}")
    p = subprocess.run([sys.executable, "-I", str(HERE / "drive.py"), "--tier", "3", str(Path(root) / "missing")], capture_output=True, text=True, timeout=60)
    check("a missing directory is a stop with exit 2", p.returncode == 2 and json.loads(p.stdout)["status"] == "stop", f"{p.returncode} {p.stdout[:120]}")

print()
print("drive: all checks passed" if failures == 0 else f"drive: {failures} check(s) failed")
sys.exit(1 if failures else 0)
