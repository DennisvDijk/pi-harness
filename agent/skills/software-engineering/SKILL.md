---
name: software-engineering
description: The standard flow for code changes in a repository — spec, test-first implementation, quality gates, independent verification, merge request. Use whenever you write or change code, including tools and scripts in a workspace.
---
# Software engineering

1. **Understand before changing.** Read the code, tests and the repo's AGENTS.md. For a feature or
   anything ambiguous, use the `spec` skill first; for a bug, reproduce it with a failing test.
2. **Work on a branch** (or worktree), never on main.
3. **Small, verifiable steps.** Implement against the acceptance criteria; run the relevant tests
   after each step. Match the surrounding code's style and idioms.
4. **The quality gate decides "done"**: it runs automatically when you try to finish (the repo's
   `.pi/gates.sh` or auto-detected checks). Never weaken a test, rule or gate to pass it.
5. **Independent verification** for anything beyond a small, local change: the `merge-ready`
   skill (gates in full mode, read-only reviewers, adversarial tests, cross-checked findings,
   evidence report).
6. **Hand over** with the evidence report; pushing needs the user's confirmation, merging is
   theirs.
7. **Long work:** `handoff` skill before ending a session; in a workspace also a task file
   (`tools/task`).
