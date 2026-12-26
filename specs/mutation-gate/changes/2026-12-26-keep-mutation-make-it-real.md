# Delta: keep mutation testing, make the gate measure it

Status: **accepted** by the repository owner on 2026-12-26 (in chat) and merged into `spec.md`. Evidence: ledger
`gfv-ledger` in eleuth's files store; report under `gfv-map`.

**Verdict: keep mutation testing. Do not replace it with formal verification.** Formal model checking is an extra,
optional check for concurrent-state and protocol changes, and never stands in for the mutation gate.

## MODIFIED Requirements

- **FR-001** At tiers 2 and 3 the `gates` command passes the mutation gate only when the `--mutation` command exits 0 and its last line of output is a mutation report naming the number of mutants run, at least 1 unless every changed file is listed as not mutated, the surviving mutants, and the changed files it did not mutate; at tier 1 with no command it passes and reports the gate as skipped.
  - check: `bash scripts/test-mutation-gate.sh`
  - Scenario: a command that exits 0 without a report
    - Given a slice at tier 2
    - When `gates` runs with `--mutation true`
    - Then the mutation gate fails and says no mutation report was found
  - Scenario: nothing was mutated
    - Given a mutation command that exits 0 and reports 0 mutants
    - When `gates` runs at tier 2
    - Then the mutation gate fails unless the report lists every changed file as not mutated, which the merge packet shows

## ADDED Requirements

- **FR-002** The mutation gate fails while any surviving mutant on a changed line has neither been killed nor been waived with a written reason, and no mutation-score percentage is used as a pass criterion.
  - check: `bash scripts/test-mutation-gate.sh`
  - Scenario: an unwaived survivor
    - Given a mutation report with one survivor on a changed line and no waiver
    - When `gates` runs, even though the command exited 0
    - Then the gate fails and names the file and line
  - Scenario: a waived survivor
    - Given the same survivor with a waiver reason
    - When `gates` runs
    - Then the gate passes

- **FR-003** Every waiver and every changed file that was not mutated appears in the merge packet, the latter under "Not checked".
  - check: `python skills/ck-deliver/scripts/test_slice.py`
  - Scenario: a waiver is visible to the human
    - Given a slice that passed with one waived mutant
    - When the merge packet is written
    - Then it shows the mutant, its location and the reason

- **FR-004** A formal model check, when a change declares one, runs in addition to the mutation gate and does not satisfy it.
  - check: `bash scripts/test-mutation-gate.sh`
  - Scenario: model check offered as the mutation command
    - Given a tier-3 slice whose `--mutation` command runs only a model checker
    - When `gates` runs
    - Then the mutation gate fails because there is no mutation report

## Open decisions

- **DEC-001** May the agent that wrote the change also write a waiver?
  - disposition: human
  - owner: repository owner
  - options: agent writes, human sees it in the packet; only the human waives
  - recommend: agent writes, human sees it in the packet
  - reason: most raw mutants are unproductive, so a human-only rule would stop nearly every slice; the packet keeps waivers visible
  - decided: agent writes, human sees it in the packet (owner, 2026-12-26)
  - affects: FR-002, FR-003

- **DEC-002** What happens to a tier 2 or 3 change in a language with no mutation tool (shell, SQL)?
  - disposition: human
  - owner: repository owner
  - options: list as not mutated and let the human accept; fail the gate
  - recommend: list as not mutated and let the human accept
  - reason: a large part of ckstack is shell, for which the study searched no mutation tool
  - decided: list as not mutated and let the human accept (owner, 2026-12-26)
  - affects: FR-001, FR-003

## What this invalidates

No plan or tasks exist for this feature, so the FR → S → T list is empty. These carry the old meaning and would change:

- `skills/ck-deliver/scripts/sliceloop.py` 118–124 (`mutation_gate`), 255–259 and 280
- `scripts/test-one-delivery-skill.sh` 19–24: line 23, `--mutation true` passing tier 2, must now fail
- `skills/ck-deliver/SKILL.md` 110–111 and 168
- `skills/ck-ship/SKILL.md` 161 and 233 ("the repo's threshold" is defined nowhere and FR-002 replaces it)
- `skills/tasks-to-mvp/SKILL.md` 59
- `skills/ck-ship/scripts/eval_skill.py` needs no edit: "mutation" stays

## Not touched

The scope, size and oracle gates, the tier rules, review, and the merge approval.

## Cost

One gate function, one new oracle and three skill files. Each project also needs a command that prints the report: none
exists in ckstack or eleuth today. Approved 2026-12-26.
