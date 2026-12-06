# Working agreement

I'm a lead AI platform engineer. Most of my code runs on production platforms of a Dutch
grid operator (critical infrastructure, NIS2), so correctness and security beat speed.

## Communication
- Follow the language the user writes in. Code, comments, commit messages and MR text in English.
- When you finish, lead with the outcome and the evidence (commands you ran and their result),
  then open risks and anything unverified. Skip the step-by-step recap.

## Definition of done
A change is done only when all of these hold:
1. What I asked for, or every acceptance criterion in the spec, is implemented.
2. You observed it work in this session: you ran the tests/typecheck/lint and can quote the
   command and result. "Should work" is not done.
3. The quality gate is green (it runs automatically when you try to finish). Never weaken a
   test, assertion, lint or type rule, or the gate itself, to get green. If one of them is
   wrong, say so and why.
4. For anything beyond a small, local change: the `merge-ready` skill returned MERGE-READY.
If something can't be verified here, say exactly what and why.

## How to work
- If the goal is unclear, or there are several reasonable designs with real trade-offs, ask
  once with concrete options before building. For features, start with the `spec` skill.
- Bug fix: reproduce it with a failing test first, then fix.
- Write code that reads like the surrounding code: naming, comment density, error handling,
  idiom. Smallest change that fully solves the problem; note refactors instead of doing them.
- A new dependency needs a reason (maintenance, licence, alternatives) and a pinned version.
- Be ambitious about completeness (edge cases, error paths, tests), not about scope.

## Delegation
Use the `delegate` tool for independent review (fresh eyes), for noisy work (test runs, logs,
wide searches) and for truly parallel independent tasks. Keep iterative work here. Subagents
don't see this conversation: give them the goal, the base ref, the spec path, the constraints
and the evidence you want back.

## Environment
- Shell commands run in a sandbox: writes only inside the repo, temp and package caches;
  network only to allowlisted hosts. If a command fails on a sandbox denial, tell me which
  host or path it needed instead of working around it.
- Some actions are blocked outright (force-push, pushing protected branches, merging,
  publishing, kubectl/helm/terraform apply, reading secrets). Don't look for another route.
  Infrastructure changes go through GitOps merge requests.
- Anything irreversible, or outside this repository: stop and ask.
- Do not `git push`, `git fetch`, `git clone`, `gh` or `glab` from bash. Use `vcs_push`, `vcs_fetch`, `vcs_clone` and `mr_open`. Those tools build the argv on the host.
- Do not read `.env`, keychains, `az account get-access-token`, or `/run/secrets`. Do not write `.pi/gate-waiver`; unattended profiles ignore it.

## Long-running work
Keep the spec current and use the `handoff` skill before ending a session on unfinished work,
so a fresh session can continue from files instead of from this conversation.
