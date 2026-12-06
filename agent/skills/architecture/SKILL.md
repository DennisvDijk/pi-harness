---
name: architecture
description: Design and evaluate system architecture — options with trade-offs, ADRs, C4-style views, fit with existing platforms and constraints. Use for "design", "architecture", "which approach", "write an ADR", or before building anything that crosses team or system boundaries.
---
# Architecture

1. **Frame the decision.** One sentence: what must be decided, by when, and what happens if we
   don't. List the forces: functional needs, quality attributes (security, availability,
   latency, cost, operability), constraints (regulation such as NIS2 and EU residency, existing
   platforms, team skills), and what is explicitly out of scope.
2. **Gather context, don't assume it.** Workspace: `knowledge/INDEX.md` and earlier decisions via
   `tools/search/kb --type decision <topic>`. Repo: AGENTS.md, docs/, ADRs, the code itself.
   Mark everything you could not verify as an assumption.
3. **Generate 2–4 real options**, including "do nothing / extend what exists". For each: how it
   works, what it costs to build and run, how it fails, how it is secured, how it is migrated to
   and away from (exit cost).
4. **Compare** in a table against the forces. Weight what matters for this decision; say why.
5. **Recommend** one option with the conditions under which you would choose differently.
6. **Record** with `templates/adr.md` (workspace: `artifacts/reports/`, and the decision itself via
   `tools/memory/remember decision ...`; repo: `docs/adr/`). Views as Mermaid C4 diagrams in the
   ADR where they help.

Rules: prefer boring, proven technology and existing platform capabilities over new components.
Every new component needs an owner, a run cost and an exit path. Security is a force from step 1,
not a review at the end; use the `security-review` skill's threat model for designs that move data
across trust boundaries.
