# Pi trust harness

A harness around [Pi](https://github.com/earendil-works/pi) (MIT, by Mario Zechner) that decides when work is done. Gates are scripts. Reviewers run in a clean process. The sandbox is a switch, not a prompt.

Pi is pinned at **1.8.0**. The Harness Leaderboard is not why this repo exists. On 6 December 2026 the board (v0.1.16, observed 21:51 UTC) measured Pi **1.2.0** at rank 7, macro resolve 51.1% (95% CI 48.7–53.6), 2.0 points behind the leader, not tied, about $0.79 per solved task. The board only runs open models. Choose Pi because the extension API can block a tool call and refuse to settle, and because the core is small enough to read.

## Profiles

Work and personal never share a config directory, a keychain service, or a model host.

| Profile | Where it runs | Models | Sandbox default |
|---|---|---|---|
| `home` | Personal Mac, Nix or `install.sh` | home inference server vLLM and/or direct Anthropic/OpenAI. No company LiteLLM. | `srt` (Seatbelt / bubblewrap) |
| `shed` | Personal Ubuntu box or home inference server, on your tailnet | Same as home. Optional inject gateway. No company LiteLLM. | container + squid |
| `work` | Work Mac only | Company LiteLLM only. home inference server and direct provider APIs are refused. | `srt`, with a local Colima shed when IT allows a VM |

Work code does not run on the personal shed. The personal shed does not call the company gateway. `pi-harness doctor --security` checks the files you actually installed.

## Quickstart

### Home (Nix)

```bash
nix run .#pi-harness -- doctor --repo
```

The flake exposes `packages.default`, `homeManagerModules.default`, `devShells.default` and `checks.selftest` for `x86_64-linux`, `aarch64-linux`, `aarch64-darwin` and `x86_64-darwin`.

```nix
programs.pi-harness.enable = true;
programs.pi-harness.profile = "home"; # or "work" or "shed"
```

### Home or work without Nix

```bash
# Node >= 22.19, git, jq. No admin, no Docker.
./install.sh --profile home --sandbox srt --prefix ~/.local     # or --profile work
source ~/.pi/profiles/home/env.sh                                # or work
# Edit models.json. Home: home inference server and/or api.anthropic.com / api.openai.com.
# Work: only https://<company-litellm-host>, keychain service pi-work-litellm.
pi-harness doctor --security
```

`install.sh` installs Pi with `npm --ignore-scripts` and checks the integrity pin in `versions.env`. Extensions, skills and agents are copied per profile and marked not writable. `settings.json` stays writable because Pi writes it. The real write boundary is the sandbox deny list.

Work also needs the corporate CA. Copy `profiles/work/proxy.env.example`, set `NODE_USE_SYSTEM_CA=1` or `NODE_EXTRA_CA_CERTS`, and do not set `NODE_TLS_REJECT_UNAUTHORIZED=0`.

### Work shed (this Mac, while you are logged in)

Seatbelt is the default because it needs no admin and no Docker Desktop license. When IT allows a local VM:

```bash
brew install colima docker          # not Docker Desktop
./install.sh --profile work --sandbox colima --prefix ~/.local
source ~/.pi/profiles/work/env.sh
pi-harness shed up                  # Colima VZ + Rosetta
```

Each task gets its own git worktree and its own compose project. The model key is mounted only on the `gateway` service. The agent container has no secret, no SSH agent socket, and no host home. Egress is the squid allowlist, including a deny for IP literals. A LaunchAgent template is in `sandbox/work-shed/`. It runs when you are logged in, not at the FileVault window.

On macOS 26, Apple's `container` tool gives a lightweight VM per container. It needs an administrator to install the signed package, and it has no Compose. Colima is the default shed because this repo's squid profile runs on it unchanged. See [docs/adr/0006-work-shed-local.md](docs/adr/0006-work-shed-local.md).

### Personal shed (Ubuntu or home inference server, Tailscale)

```bash
./install.sh --profile shed --sandbox container --prefix ~/.local
source ~/.pi/profiles/shed/env.sh
```

Tailscale SSH, no inbound from the public internet, no subnet router, tag `tag:pi-shed`. herdr (Apache-2.0) is the session server; tmux is the fallback. mosh for the laptop and Moshi on the phone. ntfy only if `NTFY_URL` points at a host you control, and the body is the word "ready". Details: [docs/shed.md](docs/shed.md).

## What the harness enforces

The `trust` extension, in `agent/extensions/trust/`:

- Blocks destructive bash, secret reads, keychain dumps, and `az account get-access-token`.
- Runs bash in `srt` or bubblewrap. `git push`, `gh` and `glab` are not bash. They are `vcs_push`, `vcs_fetch`, `vcs_clone` and `mr_open`, with argv built on the host. Push is limited to a branch prefix (`agent/` by default), never force, never a protected branch.
- Refuses to settle while `core/quality-gate.sh` is red. `.pi/gate-waiver` does nothing until a person confirms it, and `PI_GATE_WAIVER=off` (work, shed, container) ignores the file.
- Stores gate state outside the repo. A fingerprint planted in `.git/agent-harness` is not read.
- Writes an attestation and, when `PI_ATTEST_KEY` is an SSH key outside the repo, signs it (`core/attest.sh`, `core/verify-attest.sh`).
- Starts reviewers with `--no-extensions -e trust`, `--no-skills`, `--no-context-files`, and an environment that drops tokens.

`bash test/security.sh` is the list of properties that must fail.

## Layout

```
agent/          trust extension, skills, reviewer agents
core/           guard, gates, attestation, vcs policy, audit
profiles/       home, work, shed
container/      Dockerfile, compose, squid, inject gateway, sbx, OpenShell, gVisor override
sandbox/        bubblewrap runner, work-shed (Colima) helper
nix/            package and home-manager module
evals/          seeded bugs (no model). pass^k is documented, not run in CI
docs/           threat model, ADRs, the original Dutch design, the research
```

## Develop

```bash
npm ci --ignore-scripts
bash selftest.sh ./core
bash evals/run.sh
pi-harness doctor --repo
```

GitHub Actions runs the same suite. Container image builds and a live squid process are not in CI. The squid config is checked statically (IP-literal deny before any allow). Bubblewrap is exercised when user namespaces work.

## Docs

- [Threat model](docs/threat-model.md)
- [Sandbox matrix](docs/sandbox.md)
- [Personal shed](docs/shed.md)
- [Work profile](docs/work.md)
- [Open decisions](docs/decisions-open.md)
- [Dutch design](docs/design.md) (historical; the leaderboard paragraph there is superseded by this README)
- [Research](docs/research.md) and [what was verified](docs/verification.md)

MIT. Pi is MIT. sandbox-runtime is Apache-2.0.
