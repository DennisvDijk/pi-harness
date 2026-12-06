---
name: handoff
description: Write a progress note so a fresh session can continue unfinished work without this conversation. Use before /new, before ending a session mid-task, or when context is getting long.
---
Write `.pi/progress/<branch-with-slashes-as-dashes>.md` (create the folder if needed;
it is personal working state, keep it out of commits). Overwrite the previous note; it is a
snapshot, not a log. Distilled notes, not a transcript: someone who has never seen this
conversation should be productive within two minutes.

```markdown
# Handoff: <branch> — <one-line goal>
Updated: <date> · Spec: <path or "none">
## State
<what works now, with the evidence: command → result>
## Acceptance criteria
<AC id: done / in progress / not started — one line each>
## Next steps
1. <the very next concrete action>
## Decisions (and why)
- <decision> — <reason>; rejected alternatives in a few words
## Gotchas learned
- <things that cost time and would cost time again>
## How to verify
<exact commands>
```

Then tell me in one line that the note is written and what the next step is.
