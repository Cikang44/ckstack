#!/usr/bin/env python3
"""The deterministic parts of the slice loop. S3 of the delivery-core plan.

The agent is injected, so everything here is testable without one: the retry budget and escalation, the
gates (a command, the diff scope, the batch bound), the merge packet, the guard on the local merge, and the
run record kept in the session's store.
Fail closed throughout: a gate that raises fails, and an attempt that raises counts as an attempt.
"""
import argparse
import hashlib
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path

BUDGET = 3          # attempts per slice (decision D-5)
BATCH_LIMIT = 400   # changed lines a reviewer can read in one sitting (ck-ship, step 2)
# The stop-reason table of delivery-core's SKILL.md; test_slice.py fails when the two differ.
STOP_REASONS = ("done-local", "stopped-human", "stopped-refused", "stopped-unfinished", "stopped-budget",
                "stopped-gate", "stopped-merge", "stopped-no-protocol", "stopped-limit", "stopped-time")
# Why an attempt was spent (study S2, D2). Fixed codes, so that they can be counted.
REWORK_REASONS = ("brief-incomplete", "worker-error", "spec-gap", "test-wrong", "environment")
REVIEW_OUTCOMES = ("changed", "rejected", "deferred")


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


def _digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def freeze(repo, files: list, record: Path) -> None:
    """Write the oracle files' hashes, as paths from the repository root (study S2, D4)."""
    root = Path(_root(repo))
    record.parent.mkdir(parents=True, exist_ok=True)
    record.write_text("".join(f"{_digest(root / name)}  {name}\n" for name in files), encoding="utf-8")


def frozen_gate(repo, record):
    """Passes when every frozen oracle file still has the hash it had at red. Keep the record outside the worker's
    worktree: a worker that can edit it can edit both."""
    def gate():
        entries = [line.split("  ", 1) for line in Path(record).read_text(encoding="utf-8").splitlines() if line.strip()]
        if not entries or any(len(e) != 2 for e in entries):
            return False, f"no hashes in {record}"
        root = Path(_root(repo))
        changed = [name for digest, name in entries if not (root / name).is_file() or _digest(root / name) != digest]
        return (not changed), ("the oracle changed after red: " + ", ".join(changed)) if changed else "oracle unchanged"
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


def mutation_gate(command, tier: str, cwd, base=None, waivers=None, found=None, timeout: int = 600, ignore=()):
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
            missed = sorted(changed_files(cwd, base, ignore) - set(skipped))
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


def _untracked(root, ignore=()) -> list:
    out = _git_out(root, "ls-files", "-z", "--others", "--exclude-standard", "--", *ignore)
    return [n for n in out.split("\0") if n]


def store_excludes(repo, store_dir) -> list:
    """Pathspecs that leave a files store's own entries out of the gates, when the store is a folder inside the
    gated tree (FR-140). Only its entries, and never for a store at the root, so the flag cannot hide other work."""
    if not store_dir:
        return []
    try:
        rel = os.path.relpath(Path(store_dir).resolve(), Path(_root(repo)).resolve())
    except ValueError:  # another drive
        return []
    if rel == "." or rel == ".." or rel.startswith(".." + os.sep):
        return []
    rel = rel.replace(os.sep, "/")
    return [f":(exclude,top){rel}/{entry}" for entry in ("study-store.json", "nodes", "documents", "notes", "index.sqlite*", ".lock*")]


def changed_files(repo, base: str, ignore=()) -> set:
    """Tracked changes since `base` (committed, staged or not) plus untracked files. A rename lists both
    names, and names are NUL-separated, so a space in one stays part of it."""
    root = _root(repo)
    tracked = _git_out(root, "diff", "--name-only", "-z", "--no-renames", base, "--", *ignore).split("\0")
    return {n for n in tracked if n} | set(_untracked(root, ignore))


def scope_gate(repo, base: str, declared, ignore=()):
    """Passes when the change touches only the files the slice declared."""
    def gate():
        extra = sorted(changed_files(repo, base, ignore) - set(declared))
        return (not extra), ("touched undeclared files: " + ", ".join(extra)) if extra else "only declared files changed"
    return gate


def size_gate(repo, base: str, limit: int = BATCH_LIMIT, ignore=()):
    """Passes when added plus deleted lines are within the batch bound."""
    def gate():
        root = _root(repo)
        total = 0
        # With -z a rename record is "added<TAB>deleted<TAB>" followed by the two names as their own fields.
        for record in _git_out(root, "diff", "--numstat", "-z", base, "--", *ignore).split("\0"):
            fields = record.split("\t", 2)
            if len(fields) == 3:
                total += sum(0 if n == "-" else int(n) for n in fields[:2])
        # `git diff` cannot see untracked files, and a new file is new code: count its lines too (FR-026).
        for name in _untracked(root, ignore):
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


REVIEW_PREFIX = "review-checkout."


def review_setup(repo, commit: str) -> str:
    """A throwaway detached checkout for a reviewer (study S2, D3). The commit it started at is kept beside it,
    outside the checkout, so the check does not rely on anything the reviewer can see in the tree."""
    sha = _git_out(repo, "rev-parse", "--verify", commit + "^{commit}").strip()
    holder = Path(tempfile.mkdtemp(prefix=REVIEW_PREFIX))
    wt = holder / "wt"
    _git_out(repo, "worktree", "add", "--detach", str(wt), sha)
    (holder / "commit").write_text(sha, encoding="utf-8")
    return str(wt)


def review_check(repo, directory: str):
    """(changed, detail). Removes the checkout. It detects edits and commits in the checkout; it does not stop
    writes elsewhere, and ignored files (installed dependencies) are not looked at."""
    wt = Path(directory).resolve()
    holder = wt.parent
    if wt.name != "wt" or not holder.name.startswith(REVIEW_PREFIX) or not (holder / "commit").is_file():
        raise RuntimeError(f"{directory} is not a checkout made by review-setup")
    started = (holder / "commit").read_text(encoding="utf-8").strip()
    head = _git_out(wt, "rev-parse", "HEAD").strip()
    status = _git_out(wt, "status", "--porcelain", "--untracked-files=all").strip()
    hidden = [l for l in _git_out(wt, "ls-files", "-v").splitlines() if l[:1].islower() or l[:1] == "S"]
    problems = ([f"HEAD moved from {started[:8]} to {head[:8]}"] if head != started else []) + status.splitlines() + hidden
    _git(repo, "worktree", "remove", "--force", str(wt))
    _git(repo, "worktree", "prune")
    shutil.rmtree(holder, ignore_errors=True)
    return bool(problems), "; ".join(problems)[:600] or "unchanged"


def worktree_tokens(worktree: str):
    """Token totals of the Claude Code sessions run in `worktree`, or None when there is no transcript. A session
    of another provider leaves none here, so None is not zero. A worktree shared by slices cannot be split."""
    name = "".join(c if c.isalnum() else "-" for c in str(Path(worktree).resolve()))
    seen = {}
    for log in sorted((Path.home() / ".claude" / "projects" / name).glob("**/*.jsonl")):
        for number, line in enumerate(log.read_text(encoding="utf-8", errors="replace").splitlines()):
            try:
                message = json.loads(line)["message"]
                seen[message.get("id") or f"{log.name}:{number}"] = message["usage"]
            except (ValueError, KeyError, TypeError, AttributeError):
                continue
    if not seen:
        return None
    keys = ("input_tokens", "output_tokens", "cache_read_input_tokens", "cache_creation_input_tokens")
    return {k: sum(u.get(k) or 0 for u in seen.values()) for k in keys}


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


# ---- the run record (FR-140 to FR-143): one store node per slice, one note per step

def _store_flags(args) -> list:
    flags = []
    for name in ("store", "store_dir", "project", "base_url", "key_file"):
        value = getattr(args, name, None)
        if value:
            flags += ["--" + ("base" if name == "base_url" else name.replace("_", "-")), value]
    return flags


def _store(args, *command, body: str = "") -> dict:
    """Run record.ts, the bridge to the store adapters. Raises when the store did not do what was asked."""
    bun = shutil.which("bun")
    if not bun:
        raise RuntimeError("bun is not on PATH")
    p = subprocess.run([bun, str(Path(__file__).with_name("record.ts")), *command, *_store_flags(args)],
                       input=body, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=60)
    if p.returncode != 0:
        raise RuntimeError(p.stderr.strip()[-400:] or f"exit {p.returncode}")
    return json.loads(p.stdout.strip().splitlines()[-1])


def _append(args, entry: dict) -> None:
    body = json.dumps({"time": datetime.now(timezone.utc).isoformat(), **entry})
    _store(args, "append", "--node", args.record_node, body=body)


def _record(args, out: dict, entry: dict) -> None:
    """Note this step when a record node was given. A failed write is said in the output, never in the verdict."""
    if not args.record_node:
        return
    try:
        _append(args, entry)
        out["record"] = "written"
    except Exception as error:
        out["record"] = f"not written: {error}"


def _entries(notes: list) -> list:
    entries = []
    for note in notes:
        try:
            entry = json.loads(note)
            datetime.fromisoformat(entry["time"])
        except (ValueError, KeyError, TypeError):
            continue  # a note a person wrote on the node
        entries.append(entry)
    return sorted(entries, key=lambda e: datetime.fromisoformat(e["time"]))


def lead_time(repo, base, head, default: str):
    """Seconds from the slice's first commit to the commit that brought it into the default branch, or "unknown"
    when git cannot show both (not merged, squashed, rebased, or a commit that is gone)."""
    try:
        written = [int(t) for t in _git_out(repo, "log", "--format=%at", f"{base}..{head}").split()]
        for commit in _git_out(repo, "rev-list", "--first-parent", "--reverse", f"{base}..{default}").split():
            if written and _git(repo, "merge-base", "--is-ancestor", head, commit).returncode == 0:
                return int(_git_out(repo, "log", "-1", "--format=%ct", commit)) - min(written)
    except (RuntimeError, ValueError):
        pass
    return "unknown"


def report(repo, slices: list, default: str) -> dict:
    """Per slice and over the run. A slice is first pass when it merged with no attempt spent and no amendment."""
    rows, stopped, spent, merged_count, first = [], 0, 0, 0, 0
    reasons, findings = {}, {}
    for item in slices:
        entries = _entries(item["notes"])
        stop = next((e["reason"] for e in reversed(entries) if e.get("command") == "stop"), None)
        gated = next((e for e in reversed(entries) if e.get("command") == "gates" and e.get("head")), None)
        lead = lead_time(repo, gated["base"], gated["head"], default) if gated else "unknown"
        attempts = [e for e in entries if e.get("command") == "attempt"]
        for e in attempts:
            code = e.get("reason") or "unstated"
            reasons[code] = reasons.get(code, 0) + 1
        for e in {e.get("finding"): e for e in entries if e.get("command") == "review"}.values():
            findings[e["outcome"]] = findings.get(e["outcome"], 0) + 1
        merge = next((e for e in entries if e.get("command") == "merge" and e.get("status") == "merged"), None)
        accepted = "unknown"
        if merge:
            merged_count += 1
            first += not attempts and not merge.get("amended")
            accepted = int((datetime.fromisoformat(merge["time"]) - datetime.fromisoformat(entries[0]["time"])).total_seconds())
        rows.append({"slice": item["title"], "stop": stop, "lead_time_to_merge_seconds": lead,
                     "attempts": len(attempts), "seconds_to_accepted": accepted})
        stopped += stop is not None
        spent += stop in ("stopped-gate", "stopped-budget")
    return {"slices": rows, "stopped_on_gate_or_budget": f"{spent} of {stopped}",
            "first_pass": f"{first} of {merged_count}", "rework_reasons": reasons, "review_findings": findings}


def main(argv: list) -> int:
    parser = argparse.ArgumentParser(description="Slice loop helpers for delivery-core.")
    sub = parser.add_subparsers(dest="cmd", required=True)
    red = sub.add_parser("red", help="the oracle must fail before the change")
    red.add_argument("--repo", required=True); red.add_argument("--oracle", required=True)
    red.add_argument("--expect", help="text the failure must show (a regular expression); required with --freeze")
    red.add_argument("--freeze", help="comma-separated oracle files to hash"); red.add_argument("--frozen", help="where the hashes go")
    gates = sub.add_parser("gates", help="run the scope, size, oracle and mutation gates, in order")
    gates.add_argument("--repo", required=True); gates.add_argument("--base", required=True)
    gates.add_argument("--tier", required=True, choices=["1", "2", "3"], help="mutation is required at 2 and 3")
    gates.add_argument("--declare", required=True, help="comma-separated declared files")
    gates.add_argument("--oracle", required=True); gates.add_argument("--mutation")
    how = gates.add_mutually_exclusive_group(required=True)
    how.add_argument("--frozen", help="the hash file written by red")
    how.add_argument("--no-freeze", help="why there is no frozen oracle, such as a pure refactor")
    gates.add_argument("--waivers", help='JSON list of {"id", "reason"} for surviving mutants')
    gates.add_argument("--model-check", help="optional extra gate; it never stands in for --mutation")
    gates.add_argument("--limit", type=int, default=BATCH_LIMIT)
    attempt = sub.add_parser("attempt", help="count a failed attempt; escalate when the budget is spent")
    attempt.add_argument("--state", required=True); attempt.add_argument("--failure", required=True)
    attempt.add_argument("--budget", type=int, default=BUDGET)
    attempt.add_argument("--reason", choices=REWORK_REASONS, help="required with --record-node")
    review = sub.add_parser("review", help="record what became of a review finding")
    review.add_argument("--finding", required=True); review.add_argument("--outcome", required=True, choices=REVIEW_OUTCOMES)
    setup = sub.add_parser("review-setup", help="make a throwaway checkout for a reviewer")
    setup.add_argument("--repo", required=True); setup.add_argument("--commit", required=True)
    verify = sub.add_parser("review-check", help="fail if the reviewer changed the checkout, then remove it")
    verify.add_argument("--repo", required=True); verify.add_argument("--dir", required=True)
    tok = sub.add_parser("tokens", help="token totals of the sessions run in a worktree")
    tok.add_argument("--worktree", required=True)
    merge = sub.add_parser("merge", help="merge a branch into a local integration branch")
    merge.add_argument("--repo", required=True); merge.add_argument("--branch", required=True)
    merge.add_argument("--into", required=True)
    merge.add_argument("--amended", action="store_true", help="the orchestrator fixed or widened the slice itself")
    stop = sub.add_parser("stop", help="record why a slice stopped")
    stop.add_argument("--reason", required=True)
    rep = sub.add_parser("report", help="lead time to merge and stop shares, from the records and git")
    rep.add_argument("--repo", required=True); rep.add_argument("--default", required=True, help="the default branch")
    rep.add_argument("--run-node", required=True, help="the node whose children are the slice nodes")
    for p in (red, gates, attempt, merge, stop, review, tok):
        p.add_argument("--record-node", required=p in (stop, review), help="the slice's node in the store")
    for p in (red, gates, attempt, merge, stop, review, tok, rep):
        p.add_argument("--store", choices=["files", "itsaplan"]); p.add_argument("--store-dir")
        p.add_argument("--project"); p.add_argument("--base-url", help="the itsaplan origin (--base is a commit here)")
        p.add_argument("--key-file", help="the file holding the itsaplan key")
    attempt.add_argument("--wall-limit", type=int, help="seconds since the slice's first record note")
    args = parser.parse_args(argv)

    if args.cmd == "stop":
        if args.reason not in STOP_REASONS:
            print(json.dumps({"error": f"unknown stop reason {args.reason!r}: use one of {', '.join(STOP_REASONS)}"}))
            return 2
        try:
            _append(args, {"command": "stop", "reason": args.reason})
        except Exception as error:
            print(json.dumps({"error": f"not written: {error}"}))
            return 2
        print(json.dumps({"record": "written", "reason": args.reason}))
        return 0
    if args.cmd == "tokens":
        out = {"tokens": worktree_tokens(args.worktree)}
        _record(args, out, {"command": "tokens", "tokens": out["tokens"]})
        print(json.dumps(out))
        return 0
    if args.cmd == "review":
        try:
            _append(args, {"command": "review", "finding": args.finding, "outcome": args.outcome})
        except Exception as error:
            print(json.dumps({"error": f"not written: {error}"}))
            return 2
        print(json.dumps({"record": "written"}))
        return 0
    if args.cmd in ("review-setup", "review-check"):
        try:
            if args.cmd == "review-setup":
                print(json.dumps({"dir": review_setup(args.repo, args.commit)}))
                return 0
            changed, detail = review_check(args.repo, args.dir)
        except (RuntimeError, OSError) as error:
            print(json.dumps({"error": str(error)}))
            return 2
        print(json.dumps({"ok": not changed, "detail": detail}))
        return 1 if changed else 0
    if args.cmd == "report":
        try:
            slices = _store(args, "report", "--run-node", args.run_node)["slices"]
            print(json.dumps(report(args.repo, slices, args.default)))
        except Exception as error:
            print(json.dumps({"error": str(error)}))
            return 2
        return 0
    if args.cmd == "red":
        if bool(args.freeze) != bool(args.frozen) or (args.freeze and not args.expect):
            print(json.dumps({"ready": False, "reason": "--freeze, --frozen and --expect go together"}))
            return 2
        status, detail, stdout = _run(args.oracle, args.repo)
        reason = {"passed": "the oracle already passes: there is no failing test for this change",
                  "failed": "the oracle fails before the change",
                  "did-not-run": "the oracle did not run, so it is not a failing test"}[status]
        if status == "failed" and args.expect and not re.search(args.expect, detail + "\n" + stdout):
            status, reason = "did-not-run", f"the oracle failed, but not with the expected failure {args.expect!r}"
        out = {"ready": status == "failed", "reason": reason, "detail": detail}
        if out["ready"] and args.freeze:
            try:
                freeze(args.repo, [f for f in args.freeze.split(",") if f], Path(args.frozen))
            except (OSError, RuntimeError) as error:
                out.update(ready=False, reason=f"the oracle could not be frozen: {error}")
                status = "did-not-run"
        _record(args, out, {"command": "red", "status": status})
        print(json.dumps(out))
        return {"failed": 0, "passed": 1}.get(status, 2)
    if args.cmd == "gates":
        try:
            ignore = store_excludes(args.repo, args.store_dir)
        except RuntimeError:
            ignore = []  # not a repository: the gates below say so
        gate_list = [("scope", scope_gate(args.repo, args.base, [f for f in args.declare.split(",") if f], ignore)),
                     ("size", size_gate(args.repo, args.base, args.limit, ignore)),
                     ("oracle", command_gate(args.oracle, args.repo))]
        if args.frozen:
            gate_list.insert(0, ("oracle-frozen", frozen_gate(args.repo, args.frozen)))
        found: dict = {}
        gate_list.append(("mutation", mutation_gate(args.mutation, args.tier, args.repo, args.base,
                                                    args.waivers, found, ignore=ignore)))
        if args.model_check:
            gate_list.append(("model-check", command_gate(args.model_check, args.repo)))
        results = []
        for name, gate in gate_list:
            ok, detail = _safe(gate)
            results.append({"name": name, "ok": ok, "detail": detail})
            if not ok:
                break
        done = all(r["ok"] for r in results)
        out = {"ok": done, "results": results, "mutation": found}
        if args.record_node:
            _record(args, out, {"command": "gates", "ok": done, "base": args.base,
                                "head": _git(args.repo, "rev-parse", "HEAD").stdout.strip(),
                                "gates": [{"name": r["name"], "ok": r["ok"]} for r in results],
                                "no_freeze": args.no_freeze})
        print(json.dumps(out))
        return 0 if done else 1
    if args.cmd == "attempt":
        if args.wall_limit is not None and not args.record_node:
            print(json.dumps({"error": "--wall-limit is measured from the record: give --record-node and the store"}))
            return 2
        if args.record_node and not args.reason:
            print(json.dumps({"error": f"give --reason with a recorded attempt: one of {', '.join(REWORK_REASONS)}"}))
            return 2
        try:
            out = record_attempt(Path(args.state), args.failure, args.budget)
        except (OSError, ValueError) as error:
            print(json.dumps({"error": str(error)}))
            return 2
        _record(args, out, {"command": "attempt", "attempts": out["attempts"], "failure": args.failure, "reason": args.reason})
        if args.wall_limit is not None:
            try:
                first = _entries(_store(args, "notes", "--node", args.record_node)["notes"])[0]["time"]
            except Exception as error:
                out["error"] = f"the wall-time limit could not be checked: {error}"
                print(json.dumps(out))
                return 2
            if (datetime.now(timezone.utc) - datetime.fromisoformat(first)).total_seconds() > args.wall_limit:
                out.update(escalate=True, stop="stopped-time")
        print(json.dumps(out))
        return 1 if out["escalate"] else 0
    result = merge_local(args.repo, args.branch, args.into)
    _record(args, result, {"command": "merge", "status": result["status"], "branch": args.branch, "into": args.into, "amended": args.amended})
    return {"merged": 0, "conflict": 1}.get(result["status"], 2)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
