---
name: spec
description: Turn a feature request or vague idea into SPEC.md with testable acceptance criteria before any code is written. Use when starting a feature, a non-trivial change, or when requirements are ambiguous.
---
Write a spec that defines "done" so precisely that an independent verifier can check it
without talking to me. Do not write implementation code in this step.

1. Read what exists first: related code, existing specs/ADRs, tests, and recent commits in
   the area. Don't ask me what the repository can tell you.
2. Interview me about what the code can't tell you: intent, users, scope edges, failure
   behaviour, constraints (security, data residency, performance, compatibility), rollout.
   Ask in one or two rounds of concrete multiple-choice questions (use the `questionnaire`
   tool when it is available), not an open-ended chat.
   Stop asking when the answers add up to a spec.
3. Be ambitious about the product (edge cases, error states, observability, the natural
   follow-on behaviour) but stay out of low-level implementation detail: wrong technical
   detail in a spec cascades into wrong code.
4. Write `SPEC.md` at the repo root (or `.pi/specs/<branch-with-dashes>.md` if SPEC.md is taken):

```markdown
# <Title>
## Goal
<one paragraph: the user-visible outcome and why>
## Context
<what exists today, links to code/docs, constraints that aren't in the repo>
## Acceptance criteria
| ID | Behaviour (observable) | How it's verified |
|----|------------------------|-------------------|
| AC1 | Given/When/Then, one behaviour per row | test name or command + expected result |
## Non-goals
## Security & compliance
<authz model, data classification, PII, secrets, residency; "none" is an answer>
## Risks & open questions
## Rollout & rollback
<feature flag, migration order, how to undo>
```

Each criterion must be observable and have a concrete verification (a test that will exist,
a command with an expected result). "Works correctly" is not a criterion.

5. Show me the acceptance criteria table and the open questions, and wait for my go before
   implementing. When I approve, implement in a fresh context if this one is long
   (`/new`, then "implement SPEC.md").
