# Tools: reproducible capabilities as CLIs

The agent calls these through `bash` (inside the sandbox). Prefer a small, reviewed script here
over repeating a multi-step procedure in a prompt. `tools/` is protected: the agent proposes
changes, you approve them.

| Tool | What |
|---|---|
| `search/fts` | Ranked search (SQLite FTS5, BM25, stemming); `--hybrid` adds embeddings from your gateway; index auto-updates |
| `search/kb` | Exact/regex search with frontmatter filters (ripgrep) |
| `memory/remember` | Record a decision, preference or lesson with provenance; refuses duplicates and secrets |
| `task` | Task lifecycle: new, start, checkpoint, done (needs evidence), list |
| `index` | Regenerate `knowledge/INDEX.md` and `memory/INDEX.md` |
| `lint` | Validate all conventions; run by the quality gate |
| `skill-promote` | Human step: move a reviewed draft from `skills-proposed/` to `.pi/skills/` |

`infrastructure/` and `integrations/` are for your own wrappers (see their READMEs).
