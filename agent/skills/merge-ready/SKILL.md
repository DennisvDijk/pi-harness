---
name: merge-ready
description: Full pre-merge verification of the current branch — deterministic gates, independent fresh-context reviewers, adversarial tests and cross-checked findings — ending in an evidence report and a MERGE-READY / NOT READY verdict. Use before declaring any non-trivial change done or opening a merge request.
---
Goal: produce a verdict I can trust without reading the diff myself. Every claim in the
report must be backed by evidence you or a reviewer observed in this run.

Arguments, if given, name the base branch and/or the spec path.

## 0. Pin the change
- Base: the branch named in the arguments, else the merge-base with the default branch
  (`git merge-base HEAD origin/HEAD`, or `main`/`master`).
- Spec: a path in the arguments, else `SPEC.md`, `docs/SPEC.md` or `.pi/specs/<branch>.md`.
  If there is none, derive acceptance criteria from the task and the commits, list them in
  the report, and say the verdict rests on derived criteria.
- On a protected branch (main, master, develop, release/*)? Create a feature branch first.
  Then commit the work in progress (local commit, normal hooks, never push): the
  test-adversary works in a worktree of HEAD and only sees committed code.
- Size: `git diff --stat <base>`.

## 1. Deterministic gates (must pass first)
Run `~/.pi/harness/core/run-gates.sh full` and read the whole output.
- FAIL → fix the cause, re-run. Do not start reviewers on a red gate.
- WARN lines (skipped tests, suppressions, gate/CI config changes, no test changes) are not
  failures, but each needs a one-line justification in the report.
- A FAIL that says a scanner is missing means "not verified": report NOT READY and name the
  tool to install. Don't skip it.

## 2. Independent review, in parallel
One `delegate` call with `tasks`. Give every task the base ref, the spec path, a two-line
summary of the intent and the output format the agent defines. Do not include your own
reasoning about why the code is correct: they must judge cold.
- `spec-verifier`: every acceptance criterion against evidence.
- `security-reviewer`: security at critical-infrastructure bar.
- `code-reviewer`, lens `correctness`.
- `test-adversary`: only if the change contains non-trivial logic (skip for config/docs).

Large change (roughly > 400 changed lines or > 15 files) or one that touches auth, data
migrations, money, concurrency or infrastructure: add `code-reviewer` tasks for the lenses
`concurrency-and-data` and `tests` (max 6 tasks per call).

## 3. Cross-check before you act
A reviewer asked to find problems will always find something.
- For every finding of severity medium or higher: in one more `delegate` call, give each
  finding verbatim to a fresh `code-reviewer` with the instruction to refute it. Only
  `confirmed` findings count. `uncertain` high/critical findings block.
- Low findings: list them, don't act on them unless trivial and clearly right.
- Fix confirmed correctness, security and spec issues. When the test-adversary returned a
  patch with a real failing test, apply that test to the branch first, then fix the code.
- Don't "fix" style preferences, speculative abstractions or tests for impossible states.

If you changed code: back to step 1. At most three rounds; still not clean after three →
stop and report NOT READY with what remains.

## 4. Verdict
MERGE-READY only if all hold:
- the full gate is green in the final round, with every WARN justified;
- every acceptance criterion is VERIFIED with evidence (UNVERIFIED counts as not met);
- no confirmed critical/high finding open, and no uncertain critical/high finding left;
- no unexplained diff smell, and no weakened test, rule or gate.
Otherwise NOT READY. Never round up.

## 5. Evidence report
Write `.pi/evidence/<branch-with-dashes>.md` (personal state, keep it out of commits; it is
meant to be pasted into the MR description):

```markdown
# <MERGE-READY | NOT READY> — <branch> → <base>
<one-paragraph summary of what changed and why>
## Acceptance criteria
| ID | Status | Evidence |
## Gates (final round)
<PASS/FAIL/WARN lines from run-gates.sh full, plus the justification per WARN>
## Review
| Reviewer | Verdict | Confirmed | Refuted | Notes |
## Fixed during verification
## Residual risks and what was not verifiable here
## Rollout / rollback notes
```

Repo notes the reviewers returned (`REPO NOTE:` lines) go into the "Gotchas" section of the
project AGENTS.md only if I approve.

Then give me the verdict in Dutch: the verdict line, the three facts that carry it, and the
report path. Never push, open, approve or merge a merge request in this skill; tell me the
next step instead.
