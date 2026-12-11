#!/usr/bin/env python3
"""The deterministic parts of the slice loop. S3 of the ck-deliver plan.

The agent is injected, so everything here is testable without one: the retry budget and escalation, the
gates (a command, the diff scope, the batch bound), the merge packet, and the guard on the local merge.
Fail closed throughout: a gate that raises fails, and an attempt that raises counts as an attempt.
"""
import subprocess
import tempfile
from pathlib import Path

BUDGET = 3          # attempts per slice (decision D-5)
BATCH_LIMIT = 400   # changed lines a reviewer can read in one sitting (land, step 2)


def run_slice(attempt, gates, budget: int = BUDGET, precheck=None) -> dict:
    """Run `attempt(feedback)` until every gate passes or the budget is spent.

    `gates` is a list of (name, fn() -> (ok, detail)), run in order, stopping at the first failure.
    `precheck`, if given, is fn() -> (already_passes, detail): when the oracle already passes before any
    change, there is no issue-derived test and the slice is not ready, so no attempt is made.
    """
    if precheck is not None:
        already, detail = _safe(precheck)
        if already:
            return {"status": "escalate", "attempts": [],
                    "reason": f"the slice is not ready: the oracle already passes before any change ({detail})"}
    attempts, feedback = [], None
    for n in range(1, budget + 1):
        failure = None
        try:
            attempt(feedback)
        except Exception as error:
            failure = f"attempt raised {type(error).__name__}: {error}"
        if failure is None:
            for name, gate in gates:
                ok, detail = _safe(gate)
                if not ok:
                    failure = f"{name}: {detail}"
                    break
        attempts.append({"n": n, "failure": failure})
        if failure is None:
            return {"status": "passed", "attempts": attempts, "reason": ""}
        feedback = failure
    reasons = "; ".join(f"attempt {a['n']}: {a['failure']}" for a in attempts)
    return {"status": "escalate", "attempts": attempts, "reason": f"budget of {budget} attempts spent. {reasons}"}


def _safe(fn):
    try:
        ok, detail = fn()
        return bool(ok), str(detail)
    except Exception as error:
        return False, f"{type(error).__name__}: {error}"


def command_gate(command: str, cwd, timeout: int = 600):
    """A gate that passes when the shell command exits 0."""
    def gate():
        try:
            p = subprocess.run(command, shell=True, cwd=str(cwd), capture_output=True, text=True, timeout=timeout)
        except subprocess.TimeoutExpired:
            return False, f"timed out after {timeout}s: {command}"
        tail = (p.stdout + p.stderr).strip()[-600:]
        return p.returncode == 0, tail or f"exit {p.returncode}"
    return gate


def _git(repo, *args):
    return subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True)


def changed_files(repo, base: str) -> set:
    """Tracked changes since `base` (committed, staged or not) plus untracked files."""
    tracked = _git(repo, "diff", "--name-only", base).stdout.split()
    untracked = _git(repo, "ls-files", "--others", "--exclude-standard").stdout.split()
    return set(tracked) | set(untracked)


def scope_gate(repo, base: str, declared):
    """Passes when the change touches only the files the slice declared."""
    def gate():
        extra = sorted(changed_files(repo, base) - set(declared))
        return (not extra), ("touched undeclared files: " + ", ".join(extra)) if extra else "only declared files changed"
    return gate


def size_gate(repo, base: str, limit: int = BATCH_LIMIT):
    """Passes when added plus deleted lines are within the batch bound."""
    def gate():
        total = 0
        for line in _git(repo, "diff", "--numstat", base).stdout.splitlines():
            added, deleted, _ = line.split("\t", 2)
            total += (0 if added == "-" else int(added)) + (0 if deleted == "-" else int(deleted))
        return total <= limit, f"{total} changed lines" + ("" if total <= limit else f", over the bound of {limit}")
    return gate


def packet(title: str, oracle: str, result: dict, gate_results, not_checked) -> str:
    """The merge packet a human reads. The oracle comes first: with the agent writing it (D-3), it is the one
    independent thing left for the reader to check."""
    lines = [f"# Merge packet: {title}", "", "## Oracle (read this first)", "", f"    {oracle}", "",
             "## Gate results", ""]
    lines += [f"- {name}: {'pass' if ok else 'FAIL'} ({detail})" for name, ok, detail in gate_results]
    lines += ["", f"## Attempts: {len(result['attempts'])}, status {result['status']}", ""]
    lines += [f"- attempt {a['n']}: " + (a["failure"] or "passed") for a in result["attempts"]]
    lines += ["", "## Not checked", ""] + [f"- {item}" for item in not_checked]
    return "\n".join(lines) + "\n"


def _protected(repo, branch: str) -> bool:
    if branch in {"master", "main", "trunk"}:
        return True
    head = _git(repo, "symbolic-ref", "--short", "refs/remotes/origin/HEAD").stdout.strip()
    return bool(head) and branch == head.split("/", 1)[-1]


def merge_local(repo, branch: str, integration: str) -> dict:
    """Merge `branch` into the local `integration` branch, in a temporary worktree. Never into the default
    branch: that merge is the human's final decision (D-2). A conflict is aborted and leaves it unchanged."""
    if _protected(repo, integration):
        return {"status": "refused", "reason": f"{integration} is a default branch; the final merge is a human decision"}
    tmp = tempfile.mkdtemp(prefix="merge-local.")
    wt = Path(tmp) / "wt"
    added = _git(repo, "worktree", "add", str(wt), integration)
    if added.returncode != 0:
        Path(tmp).rmdir()
        return {"status": "error", "reason": "cannot check out " + integration + ": " + added.stderr.strip()}
    try:
        merged = _git(wt, "merge", "--no-ff", "-m", f"Merge {branch} into {integration}", branch)
        if merged.returncode != 0:
            _git(wt, "merge", "--abort")
            return {"status": "conflict", "reason": (merged.stdout + merged.stderr).strip()[-400:]}
        return {"status": "merged", "reason": "", "commit": _git(wt, "rev-parse", "--short", "HEAD").stdout.strip()}
    finally:
        _git(repo, "worktree", "remove", "--force", str(wt))
        _git(repo, "worktree", "prune")
        try:
            Path(tmp).rmdir()
        except OSError:
            pass
