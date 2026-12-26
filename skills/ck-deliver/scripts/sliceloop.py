#!/usr/bin/env python3
"""The deterministic parts of the slice loop. S3 of the ck-deliver plan.

The agent is injected, so everything here is testable without one: the retry budget and escalation, the
gates (a command, the diff scope, the batch bound), the merge packet, and the guard on the local merge.
Fail closed throughout: a gate that raises fails, and an attempt that raises counts as an attempt.
"""
import argparse
import json
import os
import shlex
import subprocess
import sys
import tempfile
from pathlib import Path

BUDGET = 3          # attempts per slice (decision D-5)
BATCH_LIMIT = 400   # changed lines a reviewer can read in one sitting (ck-ship, step 2)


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


SCRIPT_RUNNERS = {"bash", "sh", "python", "python3", "node", "bun"}
SCRIPT_SUFFIXES = (".sh", ".py", ".js", ".mjs", ".cjs", ".ts", ".tsx")


def _missing_script(argv: list, cwd):
    """The script an interpreter was asked to run, when it is not there. None otherwise."""
    name = os.path.basename(argv[0]).lower()
    name = name[:-4] if name.endswith(".exe") else name
    if name not in SCRIPT_RUNNERS:
        return None
    for arg in argv[1:]:
        if arg in {"-c", "-e", "-m", "--eval"}:
            return None
        if arg.startswith("-") or (name == "bun" and arg in {"run", "test"}):
            continue
        return arg if arg.lower().endswith(SCRIPT_SUFFIXES) and not (Path(cwd) / arg).exists() else None
    return None


def run_command(command: str, cwd, timeout: int = 600):
    """The (status, detail) of `_run`, for a caller that does not read the command's output."""
    return _run(command, cwd, timeout)[:2]


def _run(command: str, cwd, timeout: int = 600):
    """Run `command` without a shell and return (status, detail, stdout). The status is "passed", "failed", or
    "did-not-run" when no test verdict was produced: the command did not parse or start, timed out, named
    a script that is not there, or exited 126 or 127 (a shell that could not run something)."""
    try:
        argv = shlex.split(command)
    except ValueError as error:
        return "did-not-run", f"could not parse the command: {error}", ""
    if not argv:
        return "did-not-run", "empty command", ""
    missing = _missing_script(argv, cwd)
    if missing is not None:
        return "did-not-run", f"script not found: {missing}", ""
    try:
        p = subprocess.run(argv, cwd=str(cwd), capture_output=True, text=True, errors="replace", timeout=timeout)
    except subprocess.TimeoutExpired:
        return "did-not-run", f"timed out after {timeout}s: {command}", ""
    except OSError as error:
        return "did-not-run", f"could not run {argv[0]}: {error}", ""
    tail = (p.stdout + p.stderr).strip()[-600:] or f"exit {p.returncode}"
    if p.returncode == 0:
        return "passed", tail, p.stdout
    if p.returncode in (126, 127) or ("pytest" in argv[:3] and p.returncode in (4, 5)):
        return "did-not-run", f"exit {p.returncode}: {tail}", p.stdout
    return "failed", tail, p.stdout


def command_gate(command: str, cwd, timeout: int = 600):
    """A gate that passes when the command exits 0. The command runs without a shell: it is split with
    shlex and executed directly, so a separator, a substitution or a redirect in it is an argument, not
    an instruction. A check that needs those belongs in a script the command names."""
    def gate():
        status, detail = run_command(command, cwd, timeout)
        return status == "passed", detail
    return gate


def _report(stdout: str):
    """The mutation report on the last non-empty line of the output, or None when there is none."""
    lines = [line for line in stdout.splitlines() if line.strip()]
    try:
        data = json.loads(lines[-1])
        mutants, survived, skipped = data["mutants"], data["survived"], data["not_mutated"]
        if type(mutants) is not int or mutants < 0 or not isinstance(survived, list) or not isinstance(skipped, list):
            return None
        if not all(isinstance(s, dict) and {"id", "file", "line"} <= s.keys() for s in survived):
            return None
        if not all(isinstance(name, str) for name in skipped):
            return None
    except (IndexError, KeyError, TypeError, ValueError):
        return None
    return data


def _waivers(path) -> dict:
    """{mutant id: reason} from a JSON list of {"id", "reason"}. A waiver with no written reason is not one."""
    if not path:
        return {}
    entries = json.loads(Path(path).read_text(encoding="utf-8"))
    return {str(e["id"]): str(e["reason"]).strip() for e in entries if str(e.get("reason", "")).strip()}


def mutation_gate(command, tier: str, cwd, base=None, waivers=None, found=None, timeout: int = 600):
    """Passes on a mutation report with no surviving mutant left unwaived (FR-001, FR-002). Exit 0 alone is
    not enough, and no score is read. Tiers 2 and 3 need a command; tier 1 may go without one, and the result
    says so. `found`, if given, receives the waived mutants and the files not mutated, for the merge packet."""
    if not command:
        if tier == "1":
            return lambda: (True, "skipped: tier 1 with no --mutation command")
        return lambda: (False, f"tier {tier} requires --mutation")

    def gate():
        status, detail, stdout = _run(command, cwd, timeout)
        if status != "passed":
            return False, detail
        report = _report(stdout)
        if report is None:
            return False, "no mutation report on the last line of the output"
        skipped = report["not_mutated"]
        if report["mutants"] == 0:
            missed = sorted(changed_files(cwd, base) - set(skipped))
            if missed or not skipped:
                return False, "0 mutants ran, and these changed files are not listed as not mutated: " + ", ".join(missed)
        reasons = _waivers(waivers)
        survived = report["survived"]
        unwaived = [s for s in survived if str(s["id"]) not in reasons]
        waived = [{**s, "reason": reasons[str(s["id"])]} for s in survived if str(s["id"]) in reasons]
        if found is not None:
            found.update(waived=waived, not_mutated=skipped)
        if unwaived:
            where = ", ".join(f"{s['file']}:{s['line']}" for s in unwaived)
            return False, "surviving mutants, not killed or waived: " + where
        return True, f"{report['mutants']} mutants, {len(waived)} waived, {len(skipped)} files not mutated"
    return gate


def _git(repo, *args):
    return subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True,
                          encoding="utf-8", errors="surrogateescape")


def _git_out(repo, *args) -> str:
    """The output of a git command that must succeed. A gate that cannot read the repository fails."""
    p = _git(repo, *args)
    if p.returncode != 0:
        lines = p.stderr.strip().splitlines()
        raise RuntimeError(f"git {args[0]} failed (exit {p.returncode}): {lines[0] if lines else 'no message'}")
    return p.stdout


def _root(repo) -> str:
    """The top of the working tree, so a --repo that is a subfolder still sees the whole change."""
    return _git_out(repo, "rev-parse", "--show-toplevel").strip()


def _untracked(root) -> list:
    return [n for n in _git_out(root, "ls-files", "-z", "--others", "--exclude-standard").split("\0") if n]


def changed_files(repo, base: str) -> set:
    """Tracked changes since `base` (committed, staged or not) plus untracked files. A rename lists both
    names, and names are NUL-separated, so a space in one stays part of it."""
    root = _root(repo)
    tracked = _git_out(root, "diff", "--name-only", "-z", "--no-renames", base, "--").split("\0")
    return {n for n in tracked if n} | set(_untracked(root))


def scope_gate(repo, base: str, declared):
    """Passes when the change touches only the files the slice declared."""
    def gate():
        extra = sorted(changed_files(repo, base) - set(declared))
        return (not extra), ("touched undeclared files: " + ", ".join(extra)) if extra else "only declared files changed"
    return gate


def size_gate(repo, base: str, limit: int = BATCH_LIMIT):
    """Passes when added plus deleted lines are within the batch bound."""
    def gate():
        root = _root(repo)
        total = 0
        # With -z a rename record is "added<TAB>deleted<TAB>" followed by the two names as their own fields.
        for record in _git_out(root, "diff", "--numstat", "-z", base, "--").split("\0"):
            fields = record.split("\t", 2)
            if len(fields) == 3:
                total += sum(0 if n == "-" else int(n) for n in fields[:2])
        # `git diff` cannot see untracked files, and a new file is new code: count its lines too (FR-026).
        for name in _untracked(root):
            try:
                with open(os.path.join(root, name), "rb") as handle:
                    data = handle.read()
            except OSError as error:
                raise RuntimeError(f"cannot read the untracked file {name}: {error}")
            total += data.count(b"\n") + (1 if data and not data.endswith(b"\n") else 0)
        return total <= limit, f"{total} changed lines" + ("" if total <= limit else f", over the bound of {limit}")
    return gate


def packet(title: str, oracle: str, result: dict, gate_results, not_checked, mutation=None) -> str:
    """The merge packet a human reads. The oracle comes first: with the agent writing it (D-3), it is the one
    independent thing left for the reader to check."""
    lines = [f"# Merge packet: {title}", "", "## Oracle (read this first)", "", f"    {oracle}", "",
             "## Gate results", ""]
    lines += [f"- {name}: {'pass' if ok else 'FAIL'} ({detail})" for name, ok, detail in gate_results]
    lines += ["", f"## Attempts: {len(result['attempts'])}, status {result['status']}", ""]
    lines += [f"- attempt {a['n']}: " + (a["failure"] or "passed") for a in result["attempts"]]
    mutation = mutation or {}
    if mutation.get("waived"):
        lines += ["", "## Waived mutants", ""]
        lines += [f"- {w['file']}:{w['line']} ({w['id']}): {w['reason']}" for w in mutation["waived"]]
    lines += ["", "## Not checked", ""] + [f"- {item}" for item in not_checked]
    lines += [f"- not mutated: {name}" for name in mutation.get("not_mutated", [])]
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


def record_attempt(state: Path, failure: str, budget: int = BUDGET) -> dict:
    """Count one failed attempt in a file that survives a restart. A spent budget stays spent."""
    data = {"attempts": 0, "failures": []}
    if state.exists():
        data = json.loads(state.read_text(encoding="utf-8"))
        if not isinstance(data, dict) or not isinstance(data.get("attempts"), int) or not isinstance(data.get("failures"), list):
            raise ValueError("attempt counter file is not in the expected shape")
    if data["attempts"] < budget:
        data["attempts"] += 1
        data["failures"].append(failure)
        tmp = state.with_suffix(state.suffix + ".tmp")
        tmp.write_text(json.dumps(data), encoding="utf-8")
        os.replace(tmp, state)
    return {"attempts": data["attempts"], "budget": budget, "escalate": data["attempts"] >= budget,
            "failures": data["failures"]}


def main(argv: list) -> int:
    parser = argparse.ArgumentParser(description="Slice loop helpers for ck-deliver.")
    sub = parser.add_subparsers(dest="cmd", required=True)
    red = sub.add_parser("red", help="the oracle must fail before the change")
    red.add_argument("--repo", required=True); red.add_argument("--oracle", required=True)
    gates = sub.add_parser("gates", help="run the scope, size, oracle and mutation gates, in order")
    gates.add_argument("--repo", required=True); gates.add_argument("--base", required=True)
    gates.add_argument("--tier", required=True, choices=["1", "2", "3"], help="mutation is required at 2 and 3")
    gates.add_argument("--declare", required=True, help="comma-separated declared files")
    gates.add_argument("--oracle", required=True); gates.add_argument("--mutation")
    gates.add_argument("--waivers", help='JSON list of {"id", "reason"} for surviving mutants')
    gates.add_argument("--model-check", help="optional extra gate; it never stands in for --mutation")
    gates.add_argument("--limit", type=int, default=BATCH_LIMIT)
    attempt = sub.add_parser("attempt", help="count a failed attempt; escalate when the budget is spent")
    attempt.add_argument("--state", required=True); attempt.add_argument("--failure", required=True)
    attempt.add_argument("--budget", type=int, default=BUDGET)
    merge = sub.add_parser("merge", help="merge a branch into a local integration branch")
    merge.add_argument("--repo", required=True); merge.add_argument("--branch", required=True)
    merge.add_argument("--into", required=True)
    args = parser.parse_args(argv)

    if args.cmd == "red":
        status, detail = run_command(args.oracle, args.repo)
        reason = {"passed": "the oracle already passes: there is no failing test for this change",
                  "failed": "the oracle fails before the change",
                  "did-not-run": "the oracle did not run, so it is not a failing test"}[status]
        print(json.dumps({"ready": status == "failed", "reason": reason, "detail": detail}))
        return {"failed": 0, "passed": 1}.get(status, 2)
    if args.cmd == "gates":
        gate_list = [("scope", scope_gate(args.repo, args.base, [f for f in args.declare.split(",") if f])),
                     ("size", size_gate(args.repo, args.base, args.limit)),
                     ("oracle", command_gate(args.oracle, args.repo))]
        found: dict = {}
        gate_list.append(("mutation", mutation_gate(args.mutation, args.tier, args.repo, args.base,
                                                    args.waivers, found)))
        if args.model_check:
            gate_list.append(("model-check", command_gate(args.model_check, args.repo)))
        results = []
        for name, gate in gate_list:
            ok, detail = _safe(gate)
            results.append({"name": name, "ok": ok, "detail": detail})
            if not ok:
                break
        done = all(r["ok"] for r in results)
        print(json.dumps({"ok": done, "results": results, "mutation": found}))
        return 0 if done else 1
    if args.cmd == "attempt":
        try:
            out = record_attempt(Path(args.state), args.failure, args.budget)
        except (OSError, ValueError) as error:
            print(json.dumps({"error": str(error)}))
            return 2
        print(json.dumps(out))
        return 1 if out["escalate"] else 0
    result = merge_local(args.repo, args.branch, args.into)
    print(json.dumps(result))
    return {"merged": 0, "conflict": 1}.get(result["status"], 2)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
