#!/usr/bin/env python3
"""Oracle for S2 of the delivery-core plan: intake classification and frame validation. Exits 0 only if all hold."""
import json
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import intake  # noqa: E402

failures = 0


def check(name, ok, detail=""):
    global failures
    if ok:
        print(f"ok   {name}")
    else:
        failures += 1
        print(f"FAIL {name} {detail}")


# The agent labels the prompt; the code maps the label and fails closed.
for label, want in [("task", "task"), ("question", "question"), ("study", "study"), ("unsure", "unclear")]:
    got = intake.classify("Optimize the query in listNodes", label)
    check(f"label {label!r} gives {want!r} with a reason", got["kind"] == want and bool(got["reason"]), str(got))
for p in ["", "   "]:
    check(f"an empty prompt {p!r} is unclear whatever the label", intake.classify(p, "task")["kind"] == "unclear")
check("a study mention does not override the label", intake.classify("Add a case study page", "task")["kind"] == "task")
try:
    intake.classify("x y z", "maybe")
    check("an unknown label is rejected", False)
except ValueError:
    check("an unknown label is rejected", True)

GOOD = """# Frame
- **Requirement id:** FR-103
- **Problem:** Operators re-run the router by hand after every stage.
- **Non-goals:** Choosing the tier; merging to the default branch.
- **Success measure:** `test-drive.sh` exits 0 on the fixture walk.
- **Blast radius:** tier 1, because it touches only the skill scripts.
- **Tier confirmed by:** the owner
"""
r = intake.validate_frame(GOOD)
check("a complete frame is ok and yields its tier", r["ok"] and r["tier"] == "1" and r["missing"] == [], str(r))

def without(field):
    return "\n".join(l for l in GOOD.splitlines() if field not in l)

for field, label in [("Requirement id", "requirement id"), ("Problem", "problem"), ("Non-goals", "non-goals"),
                     ("Success measure", "success measure"), ("Blast radius", "blast radius"), ("Tier confirmed by", "tier confirmation")]:
    r = intake.validate_frame(without(field))
    check(f"a frame without {label} is not ok", (not r["ok"]) and any(label.split()[0].lower() in m.lower() for m in r["missing"]), str(r))

for bad in ["none", "N/A", "", "tbd"]:
    r = intake.validate_frame(GOOD.replace("Choosing the tier; merging to the default branch.", bad))
    check(f"non-goals {bad!r} does not count (ck-ship: an empty line means the frame is not finished)", not r["ok"], str(r))

r = intake.validate_frame(GOOD.replace("FR-103", "FR-3"))
check("an id that is not FR-nnn is rejected", not r["ok"], str(r))
r = intake.validate_frame(GOOD.replace("tier 1,", "somewhere small,"))
check("a blast radius that names no tier is rejected", not r["ok"] and r["tier"] is None, str(r))
r = intake.validate_frame(GOOD.replace("tier 1,", "tier 4,"))
check("a tier outside 1 to 3 is rejected", not r["ok"], str(r))
r = intake.validate_frame(GOOD.replace("**Tier confirmed by:** the owner", "**Tier confirmed by:** tbd"))
check("a placeholder confirmation does not confirm the tier", not r["ok"], str(r))
r = intake.validate_frame(GOOD + "- **Problem:** a second problem line\n")
check("a field written twice is rejected, not silently the first", not r["ok"], str(r))

# Command line: one JSON object each.
def cli(*args, stdin=None):
    return subprocess.run([sys.executable, "-I", str(HERE / "intake.py"), *args], capture_output=True, text=True, timeout=60, input=stdin)

fix = GOOD + "- **Vulnerability fix:** yes\n"
whole = fix + "- **Root cause:** the path is joined unchecked\n- **Same class searched:** every path join in scripts/\n"
check("a vulnerability fix with both lines passes", intake.validate_frame(whole)["ok"])
for line, name in (("Root cause", "root cause"), ("Same class searched", "same class searched")):
    r = intake.validate_frame(re.sub(rf"(\*\*{line}:\*\*).*", r"\1 tbd", whole))
    check(f"a vulnerability fix with a placeholder {name} is refused", not r["ok"] and name in r["missing"][0], str(r))
check("a vulnerability fix with neither line is refused", len(intake.validate_frame(fix)["missing"]) == 2)
check("an ordinary change needs neither line", intake.validate_frame(GOOD)["ok"])
check("a mark that is not yes or no is refused", not intake.validate_frame(GOOD + "- **Vulnerability fix:** maybe\n")["ok"])
p = cli("classify", "--kind", "task", "Fix the plan coverage bug")
check("classify prints one JSON object", p.returncode == 0 and json.loads(p.stdout)["kind"] == "task", p.stdout + p.stderr)
f = HERE / "_frame_fixture.md"
f.write_text(GOOD)
try:
    p = cli("frame", str(f))
    check("frame prints one JSON object and exits 0 for a complete frame", p.returncode == 0 and json.loads(p.stdout)["ok"] is True, p.stdout + p.stderr)
    f.write_text(without("Problem"))
    p = cli("frame", str(f))
    check("frame exits 1 for an incomplete frame", p.returncode == 1 and json.loads(p.stdout)["ok"] is False, p.stdout + p.stderr)
finally:
    f.unlink()
q = cli("classify", "Fix the plan coverage bug")
check("classify without a label is a usage error", q.returncode == 2, q.stdout + q.stderr)
p = cli("frame", str(HERE / "no-such-file.md"))
check("a missing frame file is an error with exit 2", p.returncode == 2, p.stdout + p.stderr)

print()
print("intake: all checks passed" if failures == 0 else f"intake: {failures} check(s) failed")
sys.exit(1 if failures else 0)
