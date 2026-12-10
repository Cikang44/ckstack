# WS4 — Knowledge-store conventions and provenance

Source: `agent://ProvenanceTooling` (scout, 56 calls — over its 35 budget; noted).
All URLs accessed 2026-12-08. Task IDs: T4.1 (ADR/atomic notes), T4.2 (supersession).

## The instrument that beats everything else found

### F4.1 The IPCC uses **two independent axes plus an explicit "do not grade" state**.
Grade: V — IPCC AR5 Uncertainty Guidance Note ¶8-10; Climatic Change 2011.
Detail: **evidence** ∈ {limited, medium, robust} (type, amount, quality, consistency)
× **agreement** ∈ {low, medium, high} → confidence {very low … very high}, and
"there is flexibility in this relationship". ¶10 defines a *separate* likelihood
scale (virtually certain 99-100% … exceptionally unlikely 0-1%) used only when the
finding is quantifiable. **¶9 case (A): "Confidence should not be assigned; assign
summary terms for evidence and agreement."**
Relevance (D1): strictly more informative than `?`. The skill's `?` conflates
"no basis exists" with "sources conflict"; IPCC can express *ungradeable but
reported*, which is the honest state for a thin evidence base.

### F4.2 Collapsing dimensions into one grade produces **anomalous rankings** — a documented defect, not a stylistic preference.
Grade: V — Glasziou, Vandenbroucke & Chalmers, BMJ 2004 (PMC313908).
Detail: "hierarchies can lead to anomalous rankings": a level-1 claim from a
systematic review of few small poor RCTs outranks a level-2 claim from one large
well-conducted multicentre RCT. Diagnosis: the problem "arises because of the
objective of collapsing the multiple dimensions of quality (design, conduct, size,
relevance, etc) into a single grade". Remedy: "a brief summary of the central
evidence … coupled with a brief appraisal of why particular quality dimensions are
important". Counter-consideration in the same paper: hierarchies "can help
practitioners find the best relevant evidence" ⟹ the fix is structure that does not
compress, not no structure.

### F4.3 GRADE prunes domains that prove unusable — 20-year precedent for level-gating.
Grade: V — Core GRADE, BMJ 2025;389:e081903.
Detail: the third upgrade domain was **removed**: "Previous GRADE guidance that
included the possibility of rating up as a result of predictable direction of
plausible confounding has proved too difficult to apply and too rarely applicable
to be part of Core GRADE."
Relevance (D2): the strongest precedent for cutting protocol steps by effort level.

## Supersession at scale

### F4.4 Three independent traditions agree: never rewrite, always append a correction
that points at the old record. They differ in **who enforces it**.
Grade: V — nanopublications; W3C PROV-DM; bitemporal (Fowler/Snodgrass).
Detail:
- **Nanopublications**: identifiers are content-hashed Trusty URIs, so "the content
  cannot change without the address changing too". "Once published … it cannot be
  edited … Instead of editing, one publishes a new version that supersedes … instead
  of deleting, one publishes a retraction." **Immutability is a property of the
  identifier, not a rule agents must obey.**
- **PROV-DM** distinguishes *the thing changed* (invalidate + new entity +
  `wasRevisionOf`) from *we learned more* — a distinction the skill's single
  "cancelled" status does not make.
- **Bitemporal**: record time "is append only. We don't change what we thought we
  knew … We just append the later knowledge we gained."

### F4.5 SQL:2011 system-versioning makes the audit trail **unforgeable at the storage layer**.
Grade: V — Kulkarni & Michels, SIGMOD Record.
Detail: "users are not allowed to assign or change the values of Sys_start or
Sys_end … they are assigned … automatically by the database system"; "users are not
allowed to update or delete historical system rows".
Relevance (D5): the skill's Rule 1 is a *norm addressed to a cooperative agent*.
This is the same rule as a constraint the writer cannot violate. If the ledger ever
moves to structured storage, adopt it.

### F4.6 Publishing separates **correction / expression of concern / retraction**, and
requires the flawed record to stay visible.
Grade: V — COPE retraction guidelines v2 (2019); NISO CREC RP-45-2024.
Detail: rationale verbatim: "Retaining the original work ensures transparency of the
published record, as online versions may have been accessed and cited … prior to
retraction." NISO requires the status be "identifiable when accessed through APIs" —
the correction must propagate to automated consumers, not just the human view.
Relevance (D5): a graduated severity vocabulary the skill's single "cancelled" lacks.

### F4.7 ADRs: sequential monotonic IDs + status field + **generated back-links**.
Grade: V (Nygard) / R (tooling).
Detail: "Numbers will not be reused"; "If a decision is reversed, we will keep the old
one around, but mark it as superseded." Status ∈ {proposed, accepted, deprecated,
superseded-with-reference}. `adr new -s3` rewrites **both** sides; `adr link 4 Amends 2`
writes both directions.
Relevance (D5): the cheapest mechanism that preserves audit — because the
back-reference is *generated*, not remembered. That is the step humans forget.

### F4.8 Every durable record should carry a **review/expiry date**, not only "volatile" ones.
Grade: R — Zimmermann, ADR review checklist.
Detail: "Does the ADR define a validity period or review date?" The skill sets
re-verify dates only on facts it *guessed* were volatile — and the set of volatile
subjects is itself a guess.

## Claims about identity and atomicity

### F4.9 **Assertion ≠ proposition**, and an assertion's identity includes the agent and
the occasion.
Grade: V — SEPIO (ICBO 2016).
Detail: "The identity of a particular assertion is dependent upon (1) what it claims
to be true, (2) the agent asserting it, and (3) the occasion."
Relevance (D5): two runs re-deriving the same claim are **two assertions of one
proposition** — exactly the distinction the ledger loses, and the reason a
re-verified fact looks like a duplicate.

### F4.10 Atomicity is **not a rigid law**, and claim-per-note produces underdeveloped notes.
Grade: V — zettelkasten.de; Matuschak.
Detail: "It is not a rigid law, but a guiding compass." Imposing atomicity on input
"nudges us to underdeveloped notes … most notes contain merely one statement."
Matuschak: a note should be "only about one thing—but which, as much as possible,
capture the entirety of that thing"; "no clear litmus test … just a bunch of
tradeoffs".
Relevance (D2): keep one **claim** per item; do not shrink to one **sentence**.
Also supplies the missing retrieval criterion: "Evergreen note titles are like APIs".

### F4.11 Wikidata: **rank is orthogonal to references**, and there are three ranks + a
machine-readable deprecation reason.
Grade: V — Wikidata Help:Ranking.
Detail: "Ranks should not be confused with references … References merely state where
a data value comes from; ranks indicate what data value is considered the most
correct." Deprecated covers "outdated knowledge (i.e. information that was never
correct, but was at some point thought to be)" — precisely Rule 1's case.
Relevance (D1): a deployed at-scale precedent for "grade is a rank over competing
values, not a property of a source".

## Empirical rot — the case for the store being the memory

### F4.12 Documentation does not co-evolve with the artefact; most inconsistencies are
the documentation's fault; stale docs are still used.
Grade: V — Lethbridge/Singer/Forward 2003; Wen et al. ICPC 2019; Feilkas et al. ICPC 2009.
Detail: 68% agree docs are "always outdated", yet 81% agree docs "can be useful, even
though … not the most up-to-date"; in shadowing, engineers consulted docs **3% of the
time (12 of 357 events)**. 1.3B AST-level changes across 1,500 systems: code and
comments co-evolve in only **7%** (method) / **13%** (class) of changes. 72-90% of
doc-vs-code differences "are due to flaws in the documentation".
Relevance (D4): the empirical case against trusting any prose paragraph — including
the skill's own charter status block.

### F4.13 Citation URLs decay, and **HTTP 200 is not evidence the content is there**.
Grade: V — Zittrain, Albert & Lessig, *Perma*, 127 Harv. L. Rev. F. 176 (2014).
Detail: >70% of journal URLs and 50% of US Supreme Court opinion URLs suffer
reference rot. Of 353 links returning HTTP 200, only 277 (78.5%) still led to the
cited material — **~21% of "working" links were soft-404s, redirects or materially
changed**. Rot "increases with the age of the publication" — the empirical basis for
the skill's ~12-month recency rule.
Relevance (D4): a URL + access date is a *decaying pointer*. If a fact is load-bearing,
capture the quoted passage, not just the link.

### F4.14 The only mitigation that removes the bookkeeping is **derivation**, and it caps
out at the judgement parts.
Grade: R — Martraire; LangChain; Sourcegraph.
Detail: "A living document is … evolving at the same pace as the system it describes",
achieved "through automation". Docs-as-code caution: "Putting docs in Git fixes where
documentation lives. It doesn't fix whether documentation is still true." And the
honest limit: derivation "removes the human step drift depends on, then caps out fast,
because what matters most — why a decision was made and what breaks if you change it —
isn't in the code in a form any generator can extract."
Relevance (D2/D5): derive the counts and tallies; never hand-maintain them.

### F4.15 **No adopted standard schema** exists for "a claim with sources and a confidence".
Grade: V (for the absence) / `?` (for any ratified schema not found).
Detail: schema.org `Claim` says outright "At this time, Schema.org does not define any
types of relationship between claims." Nanopublications are community guidelines
(`working_draft` URL). SEPIO is "in its early stages of development". The closest
match, **IETF draft-watts-research-evidence-bundle-02** (Nov 2026), proposes exactly
the target record — `claim_status`, `evidence_tier` T1-T4, sources with URI +
retrieval timestamp + SHA-256, `falsifiers`, `confidence_rationale` — and **disclaims
itself**: "not a standard and must not be cited as an accepted protocol."
Its borrowable normative rules: "Unknown values MUST remain explicit. A missing
posterior MUST NOT be encoded as a probability of zero"; "A numerical confidence value
MAY be included only with a documented scale and rationale."
Relevance (D1/D6): the skill must pick and borrow, and should say so. Note the
`falsifiers` field — the skill has none.

## Gaps

- Nanopublication formal status unresolved (no W3C/IETF/ISO ratification found).
- PROV-O normative text read only via search index, not end to end.
- **No peer-reviewed study of derivation-based drift reduction** — "derivation works"
  rests on mechanism + practitioner report (R), not measured drift.
- **No quantified cost of full PROV modelling**; the claim that it is too heavy for a
  10-35 call run is the agent's inference, not a citation.
- No evidence anyone has applied ADR status semantics to a *research fact* ledger —
  the transfer is structural, and the agent flagged the borrowed part explicitly.
- This agent used **56 calls against a 35 budget** — over-budget, and it produced
  the most findings. Worth noting as evidence about the budget table.