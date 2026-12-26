# Delta: a way to report a vulnerability, and a root cause for each fix

Status: **accepted** by the repository owner on 2026-12-27 (in chat) and merged into `spec.md`. Evidence: ledger `sfr-ledger` in eleuth's files store (F2.3, F2.8, F2.9, F2.12, F2.14,
F2.15); report under `sfr-map`.

New capability, so a new feature folder. Nothing is MODIFIED or REMOVED.

Not adopted: signed tags checked by `install.sh`, checksums, SLSA, attestations, SBOM. The installed skills are links
that follow the checkout, so a check at install time covers nothing that changes afterwards.

## ADDED Requirements

- **FR-135** `SECURITY.md` at the repository root names a private route for reporting a vulnerability, says which version is supported, and says what a reporter can expect to happen next.
  - check: `bash scripts/test-security-policy.sh`
  - Scenario: a reporter looks for the route
    - Given a clone of the repository
    - When they open `SECURITY.md`
    - Then it names the private route, the supported version and the next step

- **FR-136** `intake.py frame` refuses a frame marked `Vulnerability fix: yes` unless it also carries a `Root cause:` line and a `Same class searched:` line, each with a value that is not a placeholder.
  - check: `bash skills/ck-deliver/scripts/test-intake.sh`
  - Scenario: a fix with no root cause
    - Given a frame marked `Vulnerability fix: yes` with `Root cause: tbd`
    - When `intake.py frame` reads it
    - Then it exits 1 and names the root cause as missing
  - Scenario: an ordinary change
    - Given a frame with no `Vulnerability fix` line
    - When `intake.py frame` reads it
    - Then neither line is required

## Open decisions

- **DEC-001** Which private reporting route does `SECURITY.md` name?
  - disposition: human
  - owner: repository owner
  - options: GitHub private vulnerability reporting; a dedicated email address the owner supplies
  - recommend: GitHub private vulnerability reporting
  - reason: it publishes no personal address. Whether the setting is available for this repository was not verified; the owner checks and turns it on
  - decided: GitHub private vulnerability reporting (owner, 2026-12-27)
  - affects: FR-135

- **DEC-002** Is the vulnerability mark an optional line, or a field every frame must answer?
  - disposition: human
  - owner: repository owner
  - options: optional `Vulnerability fix: yes`; required `Vulnerability fix: yes or no`
  - recommend: optional `Vulnerability fix: yes`
  - reason: a required field would refuse every existing frame shape. The cost is that a fix whose author leaves the line out is not caught
  - decided: optional `Vulnerability fix: yes` (owner, 2026-12-27)
  - affects: FR-136

## Invalidation and reach

- Invalidates nothing: ADDED only.
- Touches `SECURITY.md` (new), `skills/ck-deliver/scripts/intake.py` and its tests, and the frame step of
  `skills/ck-deliver/SKILL.md`.
- `intake.py` checks that the two lines are filled in, not that the root cause is right or the search was done.
