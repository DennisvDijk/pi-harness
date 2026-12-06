---
name: planning
description: Plan and track multi-step work as durable task files — goal, acceptance criteria, plan, checkpoints, verified completion. Use for any task with more than a few steps, work that spans sessions, or when resuming earlier work.
---
# Planning

1. **Resume first.** `tools/task list active`. If a task matches the request, read its file and
   continue from the last checkpoint instead of starting over.
2. **Create** `tools/task new "<title>" --active` and fill in:
   - **Goal:** one paragraph, what done looks like.
   - **Acceptance:** checkboxes, each observable and with how it is checked.
   - **Plan:** numbered steps, small enough to verify one by one.
3. **Work the plan.** After each meaningful step: `tools/task checkpoint <id> "<what, result,
   next>"`. Update the plan in the file when it changes, so the file, not the conversation, is
   the source of truth.
4. **Delegate** independent sub-work with `delegate` (fresh context) when it is parallel or noisy;
   record what came back as a checkpoint.
5. **Finish.** Tick acceptance boxes only with evidence; write the outcome under `## Result`; then
   `tools/task done <id> --verification "<command → result or artifact path>"`. It refuses while
   boxes are open.
6. **Record what's worth remembering** (decisions, lessons) with the `knowledge-management` skill.

Backlog items stay in `tasks/backlog/` until the user prioritises them.
