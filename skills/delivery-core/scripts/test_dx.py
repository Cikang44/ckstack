"""Oracles for study S2 decisions D2 to D5. Run one group: python3 test_dx.py d2|d3|d4|d5"""
import json, os, subprocess, sys, tempfile
from pathlib import Path
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import sliceloop as s

def sh(cwd, *a): return subprocess.run(a, cwd=cwd, capture_output=True, text=True)
def cli(cwd, script, *a): return sh(cwd, sys.executable, str(HERE / script), *a)
def check(cond, label):
    print(("ok   " if cond else "FAIL ") + label)
    if not cond: check.failed = True
check.failed = False

def repo(d):
    r = Path(d) / "repo"; r.mkdir()
    for a in (["init", "-q", "-b", "main"], ["config", "user.email", "t@t"], ["config", "user.name", "t"]): sh(r, "git", *a)
    (r / "a.txt").write_text("a\n"); sh(r, "git", "add", "-A"); sh(r, "git", "commit", "-qm", "base")
    return r

def d2(d):
    def note(command, t, **kw): return json.dumps({"time": f"2026-01-01T00:{t:02d}:00+00:00", "command": command, **kw})
    slices = [{"title": "S-1", "notes": [note("red", 0, status="failed"), note("merge", 10, status="merged")]},
              {"title": "S-2", "notes": [note("red", 0, status="failed"), note("attempt", 5, attempts=1, reason="brief-incomplete"),
                                         note("review", 6, finding="R1", outcome="changed"), note("review", 7, finding="R2", outcome="rejected"), note("merge", 30, status="merged")]},
              {"title": "S-3", "notes": [note("red", 0, status="failed"), note("merge", 9, status="merged", amended=True)]}]
    out = s.report(str(repo(d)), slices, "main")
    check(out.get("first_pass") == "1 of 3", "first pass counts only slices merged with no attempt and no amendment")
    check(out.get("rework_reasons") == {"brief-incomplete": 1}, "rework reasons are counted by code")
    check(out.get("review_findings") == {"changed": 1, "rejected": 1}, "review outcomes are counted")
    check(out["slices"][1].get("seconds_to_accepted") == 1800, "time from first record to merge")
    state = Path(d) / "attempts.json"
    p = cli(d, "sliceloop.py", "attempt", "--state", str(state), "--failure", "x", "--record-node", "n", "--store", "files", "--store-dir", d)
    check(p.returncode == 2 and "--reason" in p.stdout and not state.exists(), "a recorded attempt without a reason code is refused")
    p = cli(d, "sliceloop.py", "attempt", "--state", str(state), "--failure", "x", "--reason", "nonsense")
    check(p.returncode == 2, "an unknown reason code is refused")

def d3(d):
    r = repo(d)
    def setup():
        p = cli(r, "sliceloop.py", "review-setup", "--repo", str(r), "--commit", "HEAD")
        return json.loads(p.stdout)["dir"] if p.returncode == 0 else None
    def verify(path): return cli(r, "sliceloop.py", "review-check", "--repo", str(r), "--dir", path).returncode
    w = setup(); check(bool(w) and Path(w, "a.txt").exists() and Path(w) != r, "review gets its own checkout")
    if not w: return
    check(verify(w) == 0 and not Path(w).exists(), "an untouched checkout passes and is removed")
    for label, change in (("an edited file", lambda w: Path(w, "a.txt").write_text("b\n")),
                          ("a new file", lambda w: Path(w, "new").write_text("x\n")),
                          ("a commit", lambda w: (Path(w, "a.txt").write_text("c\n"), sh(w, "git", "commit", "-qam", "r")))):
        w = setup(); change(w); check(verify(w) == 1, f"{label} fails the review")
    check(verify(str(r)) == 2 and r.exists(), "a folder review-setup did not make is refused and kept")

def d4(d):
    r = repo(d); sha = Path(d) / "oracle.sha"
    (r / "t.sh").write_text("echo 'export missing'\nexit 1\n")
    p = cli(r, "sliceloop.py", "red", "--repo", str(r), "--oracle", "bash t.sh", "--expect", "export missing", "--freeze", "t.sh", "--frozen", str(sha))
    check(p.returncode == 0 and sha.exists(), "an expected failure is ready and frozen")
    sha.unlink(missing_ok=True)
    p = cli(r, "sliceloop.py", "red", "--repo", str(r), "--oracle", "bash t.sh", "--expect", "something else", "--freeze", "t.sh", "--frozen", str(sha))
    check(p.returncode == 2 and not sha.exists(), "a failure for another reason is not red and freezes nothing")
    cli(r, "sliceloop.py", "red", "--repo", str(r), "--oracle", "bash t.sh", "--expect", "export missing", "--freeze", "t.sh", "--frozen", str(sha))
    base = sh(r, "git", "rev-parse", "HEAD").stdout.strip()
    def gates(*extra):
        return cli(r, "sliceloop.py", "gates", "--repo", str(r), "--base", base, "--tier", "1", "--declare", "t.sh", "--oracle", "true", *extra)
    check(gates("--frozen", str(sha)).returncode == 0, "an unchanged oracle passes the gates")
    (r / "t.sh").write_text("exit 0\n")
    p = gates("--frozen", str(sha)); check(p.returncode == 1 and "oracle-frozen" in p.stdout, "an edited oracle fails the gates")
    check(gates().returncode != 0, "gates without a frozen oracle or a reason are refused")
    check(gates("--no-freeze", "pure refactor").returncode == 0, "a stated reason skips the freeze")
    (r / "t.sh").unlink(); check(gates("--frozen", str(sha)).returncode == 1, "a deleted oracle fails the gates")

def d5(d):
    heads = ["Objective", "Intent", "Boundaries", "Files", "Test command", "Decisions already made", "Known traps", "Links", "If something is missing", "Report"]
    common, task, out = Path(d, "common.md"), Path(d, "task.md"), Path(d, "brief.md")
    common.write_text("## Known traps\nnone\n## If something is missing\nend blocked\n## Report\nassumptions\n")
    body = "".join(f"## {h}\nx-{i}\n" for i, h in enumerate(heads) if h not in ("Known traps", "If something is missing", "Report"))
    def build(): return cli(d, "brief.py", "--common", str(common), "--task", str(task), "--out", str(out))
    task.write_text(body); p = build()
    check(p.returncode == 0 and all(f"## {h}" in out.read_text() for h in heads), "common and task parts join into one brief")
    check(p.returncode == 0 and "brief v1 common=" in out.read_text(), "the brief carries its version marker")
    out.unlink(missing_ok=True); task.write_text(body.replace("x-1\n", "")); p = build()
    check(p.returncode == 1 and "Intent" in p.stdout and not out.exists(), "an empty heading is refused and named")
    wt = Path(d, "wt-x.y"); wt.mkdir()
    logs = Path(d, "home", ".claude", "projects", "".join(c if c.isalnum() else "-" for c in str(wt.resolve()))); logs.mkdir(parents=True)
    u = {"input_tokens": 1, "output_tokens": 2, "cache_read_input_tokens": 3, "cache_creation_input_tokens": 4}
    line = json.dumps({"message": {"id": "m1", "usage": u}})
    (logs / "s.jsonl").write_text(line + "\n" + line + "\nnot json\n")
    def tokens(p): return subprocess.run([sys.executable, str(HERE / "sliceloop.py"), "tokens", "--worktree", str(p)], capture_output=True, text=True, env={**os.environ, "HOME": str(Path(d, "home"))})
    p = tokens(wt); got = json.loads(p.stdout) if p.returncode == 0 else {}
    check(got.get("tokens") == u, "tokens are summed once per message")
    p = tokens(Path(d, "none")); check(p.returncode == 0 and json.loads(p.stdout).get("tokens") is None, "no transcript gives null, not zero")

if __name__ == "__main__":
    for group in sys.argv[1:] or ["d2", "d3", "d4", "d5"]:
        with tempfile.TemporaryDirectory() as tmp:
            try: globals()[group](tmp)
            except Exception as e: check(False, f"{group} raised {type(e).__name__}: {e}")
    sys.exit(1 if check.failed else 0)
