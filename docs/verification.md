# What was checked against the bundle

Read and, where noted, executed on 6 December 2026. The research document called these hypotheses. The code matched.

| Id | Claim | Result |
|---|---|---|
| F1 | `.pi/gate-waiver` lets the agent pass the gate | Confirmed in `core/quality-gate.sh` as shipped. Now ignored unless a person confirms, and ignored entirely when `PI_GATE_WAIVER=off`. Tested. |
| F2 | Gate state in `.git/agent-harness` is writable by the agent | Confirmed in `core/lib.sh` as shipped. State now lives outside the repo. A planted fingerprint is not read. A path inside the repo is refused. Tested. |
| F3 | The evidence report is written by the agent | Still true of `.pi/evidence/`. The new attestation is written by the host script and can be signed. CI must verify the signature. Reviewer prose is still model output. |
| F4 | The container mounts the LiteLLM key into the agent uid | Confirmed: `apiKey: "!cat /run/secrets/litellm_key"` and the secret on the `pi` service. The key is now only on `gateway`. The agent models use `injected`. The runtime image was not rebuilt in CI. |
| F5 | Delegate inherits `process.env` and every extension | Confirmed. Children get `child-env.mjs` and `--no-extensions -e <trust>`. Tested, including an end-to-end Pi run. |
| F6 | Egress allowlist includes github, pypi, npm, githubusercontent | Confirmed in the shipped `sandbox.json` and `allowlist.txt`. Runtime lists are now profile-specific and do not include registries. Registries are `allowlist.install.txt`, opt-in. |
| F7 | Squid `dstdomain` reverse-looks-up IP literals | Not executed against a live squid (no squid in this environment, and CI does not start one). Squid's ACL documentation describes the reverse lookup. The config denies IP-literal request targets before any allow. That check is static. |
| F8 | `git`/`gh`/`glab` ran unsandboxed behind regexes | Confirmed: `unsandboxedCommands` listed them. The list is empty. Bash that tries them is blocked. Typed tools cover the host path. The regexes remain for commands that still run inside the sandbox. |
| Leaderboard | Pi tied for first, OpenCode ~11× more expensive | Refuted. Live board v0.1.16 at 2026-12-06T21:51:06Z: Pi rank 7, macro 0.5114, cost per pass $0.790, OpenCode cost per pass $0.764, `tied: false`, measured version 1.2.0. |
| Pi release | 1.8.0 is current | Confirmed on npm (`@earendil-works/pi-coding-agent@1.8.0`, published 2026-12-03). Integrity pin is in `versions.env`. |
| herdr | Persistent agent sessions, Apache-2.0 | Confirmed against herdr.dev and github.com/herdrdev/herdr. Not installed in CI. |
| gitleaks 8.30.1 checksums | As in the Dockerfile | Confirmed against the upstream checksum file for linux amd64 and arm64. |

Not run here: a built container image, Colima, Apple `container`, Tart, OpenShell, a corporate proxy, Tailscale, and a live model. The reasons are in the threat model and the work/shed docs.
