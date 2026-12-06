<!-- Keep this file short (< 100 lines). Only what the agent cannot find by reading the repo.
     Re-read it after every model upgrade: delete what the model now gets right on its own.
     AGENTS.md is the cross-harness standard: Pi, Codex, Kimi and others read it. -->
# <Project name>
<One or two sentences: what this service does and who depends on it.>

## Commands
- Install: <e.g. uv sync / pnpm install / mix deps.get>
- All checks (what the settle gate runs): `.pi/gates.sh fast`
- One test file: <e.g. uv run pytest tests/test_x.py -q>
- Run locally: <command, required env vars (names only), ports>

## Conventions that aren't obvious from the code
- <e.g. errors: use app/errors.py helpers, never raise bare Exception>
- <e.g. src/legacy/ is live but don't copy its patterns>

## Gotchas
- <e.g. integration tests need DATABASE_URL, see .env.example>
- <e.g. generated client in src/gen/ — edit the OpenAPI spec instead>

## Decisions not in the repo
- <e.g. deploys: merge to main → ArgoCD syncs to test; prod via Kargo promotion by a human>
- <e.g. data must stay in eu-west-1; no new external SaaS without a DPIA>
