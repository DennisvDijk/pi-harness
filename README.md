# pi-harness

[![ci](https://github.com/DennisvDijk/pi-harness/actions/workflows/ci.yml/badge.svg)](https://github.com/DennisvDijk/pi-harness/actions/workflows/ci.yml)
[MIT](LICENSE)

A harness for the [Pi](https://github.com/earendil-works/pi) coding agent. Pi is pinned at 1.8.0 in `versions.env`.

The harness decides when a change is done. A run cannot settle while the fast gates fail. `merge-ready` is a report with gate output, secret and SAST scans, and reviewer notes. You still merge.

Work and personal do not share a config directory, a keychain item, or a model host.

## Profiles

| | Profile | Models | Machine | Default sandbox |
|---|---|---|---|---|
| 🏠 | `home` | A home inference server (vLLM) and/or `api.anthropic.com`, `api.openai.com` | Personal Mac | `srt` |
| 🛖 | `shed` | Same as home. No company LiteLLM. | An always-on Linux box on your tailnet | container + squid |
| 💼 | `work` | Company LiteLLM only. The home inference server and the public APIs are refused. | Work Mac | `srt` |

`srt` is [sandbox-runtime](https://github.com/anthropic-experimental/sandbox-runtime): Seatbelt on macOS, bubblewrap on Linux. No admin, no Docker.

The work shed, if you turn it on, is Colima on that same Mac. It is not a cloud VM. See [docs/work.md](docs/work.md) and [docs/adr/0006-work-shed-local.md](docs/adr/0006-work-shed-local.md).

## Quickstart

Needs a network the first time. `install.sh` installs Pi with `npm --ignore-scripts` and checks the integrity pin before it does. It also installs anything doctor or the gates still need, into the prefix, and skips a tool that is already new enough: git, jq, Node 22.23.5 (or any Node ≥ 22.19), Python 3.10+, ripgrep, srt, gitleaks, semgrep, and shellcheck. Checksums are in `versions.env`. `--no-deps` skips that. Colima and Docker are installed only when you pass `--sandbox colima` and Homebrew is already there.

### Home

```bash
./install.sh --profile home --sandbox srt --prefix ~/.local
source ~/.pi/profiles/home/env.sh
# edit ~/.pi/profiles/home/agent/models.json (home-inference host, or a direct API)
pi-harness doctor
```

`doctor` on a checkout of this repo, with Pi 1.8.0 on `PATH`:

```
ok    node 22.23.5 (>= 22.19)
ok    pi 1.8.0 matches the pin
ok    shipped home/work/shed model files match their policies

doctor: 0 failed, 0 warning
```

Nix, from a checkout:

```bash
nix run .#pi-harness -- doctor --repo
```

`programs.pi-harness.enable`, `profile`, and `package` are the home-manager options (`nix/hm-module.nix`). The module puts git, jq, ripgrep, Node, Python, shellcheck, gitleaks, semgrep, and OpenSSH on `home.packages`, plus bubblewrap and socat for `srt` / `bwrap`, and Colima or the Docker client when that sandbox is selected. It does not write `models.json`. `srt` is still the npm package from `install.sh`. `pi-harness uninstall` does not touch the Nix store; remove the module instead.

`nix flake check` runs the shell selftest with the Pi end-to-end tests skipped. GitHub Actions does not run Nix. There is no `flake.lock` in the repo yet.

### Work

```bash
git clone https://github.com/DennisvDijk/pi-harness.git
cd pi-harness
mise install
./install.sh --profile work --sandbox srt --prefix ~/.local
source ~/.pi/profiles/work/env.sh
pi-harness setup work
pi-harness doctor --security
```

`mise install` reads `mise.toml` (the same pins as `versions.env`). herdr is listed there as a lazy tool and is not installed until you run it. Without mise, skip that line: `./install.sh` downloads the pinned, checksummed tools itself. `--use-mise` forces mise; `--no-deps` skips tools. `pi-harness setup work` asks for the LiteLLM URL, model names, and company git host, stores the API key in the keychain item `pi-work-litellm` (never on disk), and can turn on the corporate CA without disabling TLS.

`pi-harness doctor --fix` repairs a missing tool, an old `pi` earlier on `PATH`, a missing `versions.env`, TLS verification, and a shell rc that does not source `env.sh`. It asks first unless you pass `--yes`. `pi-harness update` fast-forwards the clone recorded at install time, re-runs that install, then `doctor --security`. It refuses a dirty tree or a non-fast-forward pull.

Behind a corporate proxy, export `HTTPS_PROXY` and `NODE_EXTRA_CA_CERTS` before `mise install` / `./install.sh`. Do not set `NODE_TLS_REJECT_UNAUTHORIZED=0`.

Local VM on the work Mac, only if IT allows Virtualization.framework. This is not Docker Desktop. Homebrew has to be installed already; `install.sh` then installs Colima and Docker and records them for uninstall.

```bash
./install.sh --profile work --sandbox colima --prefix ~/.local
source ~/.pi/profiles/work/env.sh
pi-harness shed up
```

### Personal shed

```bash
./install.sh --profile shed --sandbox container --prefix ~/.local
source ~/.pi/profiles/shed/env.sh
```

Tailscale, herdr (or tmux), and mosh are described in [docs/shed.md](docs/shed.md). Do not put work repos on this machine.

## Uninstall

From a checkout (this works even when `~/.local/bin/pi-harness` is an older copy):

```bash
./install.sh --uninstall --profile work --prefix ~/.local
./install.sh --uninstall --profile work --prefix ~/.local --yes
```

The first command prints the plan. Nothing is deleted until `--yes`. Sessions stay unless you pass `--purge-sessions` (or answer the prompt on a terminal). The keychain item `pi-work-litellm` stays unless you pass `--purge-secrets`.

`~/.pi/harness`, `<prefix>/bin/pi-harness`, and `~/.local/state/pi-harness` are removed only when no other profile is installed. `--all` removes every profile and those shared files. `~/.pi/backup-harness-*` is kept. `--restore` copies back files that install replaced, using the backup recorded for that profile.

The pinned `pi` in the prefix, and any srt, scanner, Node, or Python that this `install.sh` installed, are removed only when install.sh recorded that it installed them, and only together with the shared files. A git, jq, or shellcheck you already had is left alone.

Once this version is what `pi-harness` runs, the same flags work without the checkout:

```bash
pi-harness uninstall --profile work --prefix ~/.local --yes
```

Nix/home-manager: remove `programs.pi-harness` from your configuration and run `home-manager switch`. `pi-harness uninstall` prints that and does not change the Nix store.

## How it works

```
pi
 +-- bash ---------> srt or bwrap or the container
 +-- vcs_* / mr_open -> host git, gh, or glab (fixed argv)
 +-- before settle -> quality-gate.sh (state outside the repo)
 +-- delegate -----> pi --no-extensions -e trust (clean env)

container:  agent --> gateway (adds the key) --> squid --> model host
```

Gates live in `core/`. `agent_before_settle` runs `core/quality-gate.sh`. Exit 2 sends the failure back to the model and the run continues. After five failures the gate stops blocking and says the work is not done.

`.pi/gate-waiver` does nothing until a person confirms it. Work, the shed, and the container set `PI_GATE_WAIVER=off`, which ignores the file.

Reviewers are separate `pi` processes: `--no-extensions`, only the trust extension, no skills, no `AGENTS.md`, and an environment without tokens or `SSH_AUTH_SOCK`. The adversary runs in a throwaway worktree.

`git push`, `git fetch`, `git clone`, `gh`, and `glab` are rejected in bash. The tools are `vcs_push`, `vcs_fetch`, `vcs_clone`, and `mr_open`. Push is limited to a branch prefix (`agent/` unless you change it), never force, never `main`.

In the container profile the agent has no key file. `container/gateway/inject.py` is the only process that reads the secret. Its allowlist is squid. IP-literal targets are denied before any allow rule.

Sandbox backends are listed in [docs/sandbox.md](docs/sandbox.md).

## Security

Threats, controls, and what is still open are in [docs/threat-model.md](docs/threat-model.md). `pi-harness doctor --security` reruns `test/security.sh`.

Checked in CI:

- destructive bash, secret reads, keychain and `az account get-access-token` blocked
- unconfirmed waiver ignored; `PI_GATE_WAIVER=off` still fails the gate
- gate state inside the repo refused
- home models rejected by the work profile, and the reverse
- delegate environment drops tokens, the SSH agent, and the attest key
- attestation verifies, and a tampered file does not
- bubblewrap can write the repo, cannot use the network (skipped when user namespaces are unavailable)

Not run yet:

- a built container image, or squid actually proxying a request
- Colima, Apple `container`, Docker Sandboxes, OpenShell
- a corporate proxy or TLS-inspection CA
- Tailscale
- a live model, including `pass^k` (see [evals/README.md](evals/README.md))

Details and the leaderboard correction are in [docs/verification.md](docs/verification.md).

## Configuration

| File | What it is |
|---|---|
| `profiles/<name>/profile.json` | Sandbox, waiver, model policy, remotes |
| `profiles/<name>/models.json` | Providers. `REPLACE-` hosts are yours to fill in |
| `profiles/<name>/sandbox.json` | Domain allowlist for `srt`. `unsandboxedCommands` is ignored unless `PI_TRUST_UNSANDBOXED_OPT_IN=1` |
| `profiles/work/proxy.env.example` | Corporate CA and proxy variables |
| `versions.env` | Pi, pi-lsp, sandbox-runtime, gitleaks pins |
| `~/.pi/profiles/<name>/env.sh` | Written by `install.sh`. Source it. |

Also: `./install.sh --project DIR` adds `AGENTS.md` and `.pi/gates.sh` to a repo. `./install.sh --workspace DIR` creates the filesystem-first workspace from `workspace-template/`.

`PI_ATTEST_KEY` is an SSH private key outside the repo. `core/attest.sh` signs the gate record. `core/verify-attest.sh` checks it. Work and shed set `PI_ATTEST_REQUIRED=1`.

## Layout

```
agent/          trust extension, skills, reviewer agents
core/           guard, gates, attestation, vcs policy
profiles/       home, work, shed
container/      image, compose, squid, key gateway
sandbox/        bubblewrap runner, Colima helper
nix/            package and home-manager module
evals/          seeded bugs, no model call
docs/           threat model, ADRs, design, research
```

## Testing

```bash
npm ci --ignore-scripts
bash selftest.sh ./core
bash evals/run.sh
bash bin/pi-harness doctor --repo
```

That is what [`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs.

## Docs

- [Threat model](docs/threat-model.md)
- [Sandbox backends](docs/sandbox.md)
- [Work profile](docs/work.md)
- [Personal shed](docs/shed.md)
- [What was verified](docs/verification.md)
- [Open decisions](docs/decisions-open.md)
- [Dutch design](docs/design.md) (the leaderboard paragraph there is out of date; see verification)
- [Research notes](docs/research.md) (6 December 2026)
- ADRs: [Pi](docs/adr/0001-why-pi.md), [attestation](docs/adr/0002-attestation.md), [sandboxes](docs/adr/0003-sandbox-backends.md), [personal shed](docs/adr/0004-personal-shed.md), [model split](docs/adr/0005-profile-models.md), [work shed](docs/adr/0006-work-shed-local.md), [typed VCS](docs/adr/0007-typed-vcs.md), [gate state](docs/adr/0008-gate-state.md)

## License

[MIT](LICENSE). Pi is MIT. `@anthropic-ai/sandbox-runtime` is Apache-2.0.
