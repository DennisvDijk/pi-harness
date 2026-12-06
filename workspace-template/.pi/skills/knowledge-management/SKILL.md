---
name: knowledge-management
description: Maintain the workspace's memory — record decisions, preferences and lessons with provenance, keep knowledge files current, deduplicate and supersede, regenerate indexes. Use when something is worth remembering, when knowledge is outdated or contradictory, or for periodic memory hygiene.
---
# Knowledge management

The conventions are in `knowledge/standards/workspace-conventions.md`; `tools/lint` enforces them.

## Recording
- **Is it worth it?** Record what will still be true and useful in a month, in a different task.
  Not: today's progress (that goes in the task file), raw tool output, things the repo or a
  system can tell you on demand.
- **Episodic** (decisions, preferences, lessons): `tools/memory/remember <type> "<title>"
  --source "<where it came from>" [--status assumption] [--tags a,b]`, body on stdin: the
  what, the why, and what was rejected.
- **Semantic** (facts about systems, projects, standards): a file in `knowledge/<kind>/` with
  frontmatter (`type`, `title`, `updated`, `source`, `status`). Keep one system per file.
- Facts you inferred, rather than read or were told, are `status: assumption`.

## Keeping it true
- Before adding, search: `tools/search/fts <topic>` (ranked) or `tools/search/kb <regex>` (exact). Update or supersede instead of duplicating:
  `--supersedes <old file>` keeps history and hides the old entry from search.
- Contradiction between two entries: don't pick silently; ask the user or verify against the
  source, then supersede the wrong one.
- After any change: `tools/index`, then `tools/lint`.

## Hygiene pass (when asked, or monthly)
1. `tools/lint` and fix what it reports.
2. List `assumption` entries older than 90 days; verify or mark them for the user.
3. Look for near-duplicates per folder (`tools/search/kb --files <keyword>`); merge by superseding.
4. Report what changed in `artifacts/reports/memory-hygiene-<date>.md`.

Never store credentials, tokens or personal data that the work doesn't need. The tools refuse
obvious secrets; you are responsible for the rest.
