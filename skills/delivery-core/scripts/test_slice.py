#!/usr/bin/env python3
"""Oracle for S3 of the delivery-core plan: the slice loop's deterministic parts.

Retry budget and escalation, the diff-scope and size gates, the command gate, the merge packet, and the
local merge guard. The agent is a stub; git is real, in a temporary repository. Exits 0 only if all hold.
"""
import argparse
import json
import re
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime, timedelta, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import sliceloop as sl  # noqa: E402

failures = 0


def check(name, ok, detail=""):
    global failures
    if ok:
        print(f"ok   {name}")
    else:
        failures += 1
        print(f"FAIL {name} {detail}")


def git(repo, *args):
    return subprocess.run(["git", "-C", str(repo), "-c", "user.name=t", "-c", "user.email=t@example.invalid", *args],
                          capture_output=True, text=True)


def make_repo(root, name):
    r = Path(root) / name
    r.mkdir()
    git(r, "init", "-q", "-b", "master")
    git(r, "config", "user.name", "t")
    git(r, "config", "user.email", "t@example.invalid")
    (r / "a.txt").write_text("one\n")
    git(r, "add", "-A")
    git(r, "commit", "-q", "-m", "base")
    return r


# --- the retry loop ----------------------------------------------------------------------------------
def ok_gate():
    return True, "fine"


calls = []
res = sl.run_slice(lambda fb: calls.append(fb), [("oracle", ok_gate)])
check("a slice that passes first time takes one attempt", res["status"] == "passed" and len(res["attempts"]) == 1 and calls == [None])

state = {"n": 0}
def flaky():
    state["n"] += 1
    return (state["n"] >= 2), "assertion failed: expected dark"
fb = []
res = sl.run_slice(lambda f: fb.append(f), [("oracle", flaky)])
check("a failing gate retries and the next attempt is told what failed",
      res["status"] == "passed" and len(res["attempts"]) == 2 and fb[1] is not None and "oracle" in fb[1] and "expected dark" in fb[1], str(fb))

n = {"a": 0}
res = sl.run_slice(lambda f: n.__setitem__("a", n["a"] + 1), [("oracle", lambda: (False, "still red"))])
check("a slice that never passes escalates after exactly three attempts", res["status"] == "escalate" and n["a"] == 3 and len(res["attempts"]) == 3, str(res["status"]))
check("the escalation names each failure", all("still red" in a["failure"] for a in res["attempts"]) and "still red" in res["reason"])

n["a"] = 0
res = sl.run_slice(lambda f: n.__setitem__("a", n["a"] + 1), [("oracle", lambda: (False, "red"))], budget=1)
check("the budget is a parameter", res["status"] == "escalate" and n["a"] == 1)

order = []
res = sl.run_slice(lambda f: None, [("a", lambda: (order.append("a") or False, "no")), ("b", lambda: (order.append("b") or True, ""))], budget=1)
check("gates run in order and stop at the first failure", order == ["a"], str(order))

def explode(f):
    raise RuntimeError("agent crashed")
res = sl.run_slice(explode, [("oracle", ok_gate)], budget=2)
check("an attempt that raises counts as a failed attempt", res["status"] == "escalate" and len(res["attempts"]) == 2 and "agent crashed" in res["reason"], str(res))

def bad_gate():
    raise ValueError("gate broke")
res = sl.run_slice(lambda f: None, [("oracle", bad_gate)], budget=1)
check("a gate that raises fails closed", res["status"] == "escalate" and "gate broke" in res["reason"])

ran = []
res = sl.run_slice(lambda f: ran.append(1), [("oracle", ok_gate)], precheck=lambda: (True, "the oracle already passes"))
check("an oracle that already passes means the slice is not ready: no attempt is made",
      res["status"] == "escalate" and ran == [] and "already passes" in res["reason"], str(res))

# --- the command gate --------------------------------------------------------------------------------
with tempfile.TemporaryDirectory() as root:
    root = Path(root)
    check("a command that exits 0 passes", sl.command_gate("true", root)()[0] is True)
    ok, detail = sl.command_gate(f'{sys.executable} -c "import sys; print(\'boom\'); sys.exit(3)"', root)()
    check("a command that exits non-zero fails and carries its output", ok is False and "boom" in detail)
    # The command runs without a shell: a separator or a substitution is an argument, never an instruction.
    sep_marker = root / "separator-ran.txt"
    sl.command_gate(f"echo a; touch {sep_marker}", root)()
    check("a shell separator in an oracle does not run the second command", not sep_marker.exists())
    sub_marker = root / "substitution-ran.txt"
    sl.command_gate(f"echo $(touch {sub_marker})", root)()
    check("command substitution in an oracle does not run", not sub_marker.exists())
    ok, detail = sl.command_gate("sleep 5", root, timeout=1)()
    check("a command that outlives its timeout fails", ok is False and "timed out" in detail)

    # --- diff scope and size ---------------------------------------------------------------------------
    repo = make_repo(root, "scope")
    base = git(repo, "rev-parse", "HEAD").stdout.strip()
    (repo / "a.txt").write_text("one\ntwo\n")
    check("a change to a declared file is in scope", sl.scope_gate(repo, base, ["a.txt"])()[0] is True)
    (repo / "b.txt").write_text("stray\n")
    ok, detail = sl.scope_gate(repo, base, ["a.txt"])()
    check("an untracked file outside the declaration fails the scope gate", ok is False and "b.txt" in detail, detail)
    git(repo, "add", "-A")
    ok, detail = sl.scope_gate(repo, base, ["a.txt"])()
    check("a staged file outside the declaration fails the scope gate", ok is False and "b.txt" in detail)
    check("declaring it makes it pass", sl.scope_gate(repo, base, ["a.txt", "b.txt"])()[0] is True)
    ok, detail = sl.size_gate(repo, base, limit=1)()
    check("a change over the batch bound fails the size gate", ok is False and "over" in detail, detail)
    check("a change under the bound passes", sl.size_gate(repo, base, limit=400)()[0] is True)
    # An untracked new file counts toward the size gate: a new file of any size must not pass by being untracked.
    repo_u = make_repo(root, "size-untracked")
    base_u = git(repo_u, "rev-parse", "HEAD").stdout.strip()
    (repo_u / "big.txt").write_text("x\n" * 600)
    ok, detail = sl.size_gate(repo_u, base_u, limit=400)()
    check("an untracked file over the bound fails the size gate", ok is False and "over" in detail, detail)

    # --- the merge packet ------------------------------------------------------------------------------
    result = {"status": "passed", "reason": "", "attempts": [{"n": 1, "failure": None}]}
    text = sl.packet("Persist theme", "npm test -- theme.persistence", result, [("oracle", True, "ok")], ["mutation on untouched files"])
    check("the packet shows the oracle before the gate results", 0 <= text.find("npm test -- theme.persistence") < text.find("oracle: pass"), text)
    check("the packet has a not-checked section", "Not checked" in text and "mutation on untouched files" in text)

    text = sl.packet("Persist theme", "npm test", result, [("mutation", True, "ok")], [],
                     {"waived": [{"id": "m1", "file": "a.ts", "line": 4, "reason": "log text only"}],
                      "not_mutated": ["run.sh"]})
    check("a waiver is shown with its location and reason", "a.ts:4 (m1): log text only" in text, text)
    check("a file that was not mutated is under Not checked", text.find("## Not checked") < text.find("not mutated: run.sh"), text)

    # --- the local merge guard -------------------------------------------------------------------------
    repo = make_repo(root, "merge")
    git(repo, "branch", "ck-integration")
    git(repo, "checkout", "-q", "-b", "feature")
    (repo / "f.txt").write_text("feature\n")
    git(repo, "add", "-A"); git(repo, "commit", "-q", "-m", "feature")
    git(repo, "checkout", "-q", "master")
    before = git(repo, "rev-parse", "master").stdout
    res = sl.merge_local(repo, "feature", "master")
    check("the default branch is refused: the final merge is a human decision",
          res["status"] == "refused" and git(repo, "rev-parse", "master").stdout == before, str(res))
    res = sl.merge_local(repo, "feature", "ck-integration")
    check("a merge into the integration branch succeeds", res["status"] == "merged", str(res))
    show = git(repo, "show", "ck-integration:f.txt")
    check("the integration branch holds the feature", show.stdout == "feature\n")
    check("no worktree is left behind", len(git(repo, "worktree", "list").stdout.strip().splitlines()) == 1)
    check("the default branch is untouched by a successful merge", git(repo, "rev-parse", "master").stdout == before)

    git(repo, "checkout", "-q", "-b", "clash", "master")
    (repo / "f.txt").write_text("clash\n")
    git(repo, "add", "-A"); git(repo, "commit", "-q", "-m", "clash")
    git(repo, "checkout", "-q", "master")
    tip = git(repo, "rev-parse", "ck-integration").stdout
    res = sl.merge_local(repo, "clash", "ck-integration")
    check("a conflicting merge is aborted and leaves the integration branch unchanged",
          res["status"] == "conflict" and git(repo, "rev-parse", "ck-integration").stdout == tip, str(res))
    check("no worktree is left behind after a conflict", len(git(repo, "worktree", "list").stdout.strip().splitlines()) == 1)

# --- the run record (FR-140 to FR-143), against a real files store -------------------------------------
store_module = (HERE.parent.parent / "store-contract" / "scripts" / "study-store.ts").as_uri()


def cli(*args):
    p = subprocess.run([sys.executable, "-I", str(HERE / "sliceloop.py"), *args], capture_output=True, text=True)
    lines = p.stdout.strip().splitlines()
    return p.returncode, json.loads(lines[-1]) if lines else {"stderr": p.stderr}


skill = (HERE.parent / "SKILL.md").read_text(encoding="utf-8")
table = re.findall(r"^\| `(done-local|stopped-[a-z-]+)` \|", skill, re.MULTILINE)
check("the stop reasons are the ones in the skill's table", tuple(table) == sl.STOP_REASONS, str(table))

with tempfile.TemporaryDirectory() as tmp:
    repo = make_repo(tmp, "recorded")
    base = git(repo, "rev-parse", "HEAD").stdout.strip()
    (repo / ".gitignore").write_text("")
    git(repo, "add", "-A"); git(repo, "commit", "-q", "--allow-empty", "-m", "ignore")
    base = git(repo, "rev-parse", "HEAD").stdout.strip()
    folder = repo / ".store"   # inside the gated tree, and not ignored
    seed = {"nodes": [{"id": "run", "title": "run"}] + [{"id": f"s{i}", "title": f"S{i}", "parent": "run"} for i in range(1, 5)]}
    script = Path(tmp) / "seed.ts"
    script.write_text(f"import {{ seedStore }} from {json.dumps(store_module)};\nawait seedStore({json.dumps(str(folder))}, {json.dumps(seed)});\n")
    seeded = subprocess.run([shutil.which("bun") or "bun", str(script)], capture_output=True, text=True)
    check("the fixture store is seeded", seeded.returncode == 0, seeded.stderr)
    store = ["--store", "files", "--store-dir", str(folder)]

    def gates(node, *extra):
        return cli("gates", "--no-freeze", "record test", "--repo", str(repo), "--base", base, "--tier", "1", "--declare", "a.txt",
                   "--oracle", "git --version", "--record-node", node, *store, *extra)

    def notes(node):
        return sl._entries(sl._store(argparse.Namespace(store="files", store_dir=str(folder)), "notes", "--node", node)["notes"])

    git(repo, "checkout", "-q", "-b", "slice")
    (repo / "a.txt").write_text("one\ntwo\nthree\n")
    git(repo, "commit", "-q", "-am", "work")
    code, out = gates("s1", "--limit", "1")
    last = notes("s1")[-1]
    check("a failed gate run is recorded with its time and gate",
          code == 1 and out["record"] == "written" and last["time"] and {"name": "size", "ok": False} in last["gates"], str(out))
    code, out = gates("s1")
    check("a files store inside the gated tree is neither undeclared nor counted", code == 0 and "2 changed lines" in out["results"][1]["detail"], str(out))
    (folder / "stray.txt").write_text("x\n")
    code, out = gates("s1")
    check("a file in the store folder that is not the store's is still gated", code == 1, str(out))
    (folder / "stray.txt").unlink()
    code, out = gates("missing")
    check("a refused write is reported and leaves the verdict", code == 0 and out["record"].startswith("not written"), str(out))

    code, _ = cli("stop", "--reason", "gave-up", "--record-node", "s2", *store)
    check("an unknown stop reason exits 2 and appends nothing", code == 2 and notes("s2") == [])

    counter = str(Path(tmp) / "attempts.json")
    old = json.dumps({"time": (datetime.now(timezone.utc) - timedelta(hours=2)).isoformat(), "command": "red"})
    sl._store(argparse.Namespace(store="files", store_dir=str(folder)), "append", "--node", "s3", body=old)
    code, out = cli("attempt", "--state", counter, "--failure", "red", "--reason", "worker-error", "--wall-limit", "3600", "--record-node", "s3", *store)
    check("a passed wall-time limit stops with budget left", code == 1 and out.get("stop") == "stopped-time" and out["attempts"] == 1, str(out))
    code, _ = cli("attempt", "--state", counter, "--failure", "red", "--reason", "worker-error", "--wall-limit", "1", *store)
    check("a wall limit with no record is an error", code == 2)

    for node, reason in (("s1", "done-local"), ("s2", "stopped-budget"), ("s3", "stopped-gate"), ("s4", "stopped-human")):
        cli("stop", "--reason", reason, "--record-node", node, *store)
    code, out = cli("report", "--repo", str(repo), "--default", "master", "--run-node", "run", *store)
    rows = {r["slice"]: r for r in out.get("slices", [])}
    check("two of four stopped slices ended on a gate or the budget", out.get("stopped_on_gate_or_budget") == "2 of 4", str(out))
    check("a slice not on the default branch has an unknown lead time", rows.get("S1", {}).get("lead_time_to_merge_seconds") == "unknown", str(out))
    git(repo, "checkout", "-q", "master")
    git(repo, "merge", "-q", "--no-ff", "-m", "land", "slice")
    code, out = cli("report", "--repo", str(repo), "--default", "master", "--run-node", "run", *store)
    lead = {r["slice"]: r for r in out.get("slices", [])}.get("S1", {}).get("lead_time_to_merge_seconds")
    check("a merged slice has a lead time in seconds", isinstance(lead, int) and lead >= 0, str(out))

print()
print("slice: all checks passed" if failures == 0 else f"slice: {failures} check(s) failed")
sys.exit(1 if failures else 0)
