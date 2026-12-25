# review-code: sources

Every number in `SKILL.md` carries a key from this file. Each entry has the source and a passage from it, checked
against the source on 2026-12-26. A number with no source does not go into the skill. PDF files, and pages that need a
browser, cannot be read by `evidence-study/scripts/quote-check.js`; open those by hand.

**R1** What reviewers comment on at Microsoft
- **Sources:** https://www.microsoft.com/en-us/research/wp-content/uploads/2015/05/PID3556473.pdf
- **Quote:** "Only about 15% of comments provided by reviewers indicate a possible defect"
- **Limits:** the same page puts long-term maintainability at 50% of comments or more, and finds usefulness falling noticeably from 20 changed files.

**R2** Defect types found in review
- **Sources:** https://doi.org/10.1109/tse.2008.71
- **Quote:** "we classified the defects of nine industrial (C/C++) and 23 student (Java) code reviews"
- **Limits:** about 75% of the findings did not affect visible behaviour.

**R3** Bugs that got through review
- **Sources:** https://dl.acm.org/doi/10.1145/3524842.3527997
- **Quote:** "we found 187 bugs missed in 173 pull requests"
- **Limits:** 16,779 merged Apache pull requests; semantic bugs 51.34% of those missed. A floor: only bugs noted after merge.

**R4** Readability share of human comments
- **Sources:** https://arxiv.org/html/2510.05450
- **Quote:** "human reviewers emphasized it more than"
- **Limits:** readability 46.0% of human comments on Atlassian projects, 24.5% on open-source ones.

**R5** Security weaknesses under review
- **Sources:** https://arxiv.org/html/2102.06909v1
- **Quote:** "no occurrences of dangerous functions escaped code reviews"
- **Limits:** Chromium OS. Incorrect calculation (CWE-682) was caught about 80% of the time, some classes almost never.

**R6** Analyzer false positives at Google
- **Sources:** https://abseil.io/resources/swe-book/html/ch20.html
- **Quote:** "The overall effective false-positive rate is just below 5%."
- **Limits:** a new check must stay under 10% effective false positives.

**R7** Atlassian's reviewer and human comments
- **Sources:** https://arxiv.org/html/2601.01129
- **Quote:** "code resolution rate of 38.70%, while human-written comments achieves a code resolution rate of 44.45%"
- **Limits:** over 2,000 repositories for 12 months.

**R8** Resolution by comment class
- **Sources:** https://arxiv.org/html/2510.05450
- **Quote:** "readability achieved the highest resolution rate at 43.3%"
- **Limits:** bugs 41.9%, maintainability 36.2%, design 28.6%; 4,000 generated comments over two months.

**R9** BitsAI-CR at ByteDance
- **Sources:** https://arxiv.org/html/2501.15134
- **Quote:** "ultimately reaching a peak of 26.7% by week 18"
- **Limits:** 26.7% is the share of flagged lines later changed, in Go; human comments there run 35% to 46%. Precision reached 75.0%.

**R10** Google's suggested edits
- **Sources:** https://research.google/blog/resolving-code-review-comments-with-ml/
- **Quote:** "The final model was calibrated for a target precision of 50%."

**R11** Thresholds per group
- **Sources:** https://dl.acm.org/doi/10.1145/3639477.3639746
- **Quote:** "leading to reduced performance when using a single threshold for all predictions"
- **Limits:** measured across programming languages, not defect classes.

**R12** Review size
- **Sources:** https://smartbear.com/learn/code-review/best-practices-for-peer-code-review/
- **Quote:** "developers should review no more than 200 to 400 lines of code (LOC) at a time"
- **Limits:** a tool vendor's study of one Cisco team.

**R13** Praise and questions
- **Sources:** https://arxiv.org/html/2508.09832
- **Quote:** "Questions to understand the design or implementation choices."
- **Limits:** of 1,828 labelled OpenStack comments, questions were 15% and praise 4.5%.

**R14** Findings on agent pull requests
- **Sources:** https://www.coderabbit.ai/blog/state-of-ai-vs-human-code-generation-report
- **Quote:** "AI-generated PRs contained ~1.7× more issues overall."
- **Limits:** a review-tool vendor, 470 pull requests, authorship inferred.

**R15** How many agent pull requests merge
- **Sources:** https://dl.acm.org/doi/full/10.1145/3793302.3793579
- **Quote:** "Across all agents, 71.48% of PRs (24,014) are successfully merged."
- **Limits:** of the rejected ones labelled by hand, the largest group (38%) was closed with no meaningful human review.

**R16** Gaps in generated tests
- **Sources:** https://arxiv.org/html/2610.32548
- **Quote:** "negative, null, and empty obligations have coverage of only 23.8%, 34.8%, and 38.8%"

**R17** Existing comments and what a reviewer finds
- **Sources:** https://doi.org/10.1145/3377811.3380385
- **Quote:** "participants are primed only when the existing code review comment is about a type of bug that is not normally considered"
- **Limits:** 85 developers; the comment did not reduce detection of other bugs.

**R18** Self-preference
- **Sources:** https://proceedings.nips.cc/paper_files/paper/2024/file/7f1f0218e45f5414c79c0679633e47bc-Paper-Conference.pdf
- **Quote:** "an LLM evaluator scores its own outputs higher than others"
- **Limits:** measured on summaries, not code.

**R19** Duplicated lines in human and agent code
- **Sources:** https://arxiv.org/html/2603.27130v3
- **Quote:** "duplicated lines: 27.57% vs. 14.29%"
