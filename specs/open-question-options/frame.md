# FR-104 — Open questions come with options and a recommendation

Requirement id: FR-104
Problem: The factory stops at an open question and hands it to a person as a bare question. The person must find the options and the trade-offs before the run can move. The same happens in four places: open decisions in a tier-3 spec, the human asks of the delivery skills, the open questions of an evidence report, and router study requests. In auto-deliver and orchestrated runs there is no person to answer, so the run waits for nothing it could decide itself.
Non-goals: no change to how evidence is graded or a study is run; no change to who decides tier, a default-branch merge, or a study commission (these stay human-only); no timeout; no change to the spec validator's existing decided-decision format.
Success measure: Every open question the factory raises (open decision, delivery ask, evidence open question, router study request) carries at least two options and one recommended option with a reason; in an auto or orchestrated run a non-human-only question proceeds on its recommendation with the flag "proceeding on recommendation"; no human-only item proceeds on a recommendation; the chain validator and the run record show both.
Blast radius: tier 2. Changes shared skill prose in prd-authoring, ck-deliver, factory-router and evidence-study, and the chain validator (prd-pipeline/scripts/chain.py), which other skills call. No payment, auth or migration path. The auto-deliver procedure itself is not edited by this run: its change is human-only and is listed for the owner.
Tier rule: a change with callers outside it -> tier 2
Tier confirmed by: auto-deliver (rule: a change with callers outside it), tier 2
