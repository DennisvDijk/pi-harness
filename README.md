# pi-harness

[![ci](https://github.com/DennisvDijk/pi-harness/actions/workflows/ci.yml/badge.svg)](https://github.com/DennisvDijk/pi-harness/actions/workflows/ci.yml)
[MIT](LICENSE)

A harness for the [Pi](https://github.com/earendil-works/pi) coding agent. Pi is pinned at 1.8.0. `pi-harness --version` prints the harness release.

The harness decides when a change is done. A run cannot settle while the fast gates fail. You still merge.

## Why / philosophy

Trust is enforced on the host, not promised by the model. Gates and the typed `vcs_*` tools run outside the model, and it cannot turn them off. The default is a small sandbox (`srt`, or a container when you choose it); you widen that on purpose. Installs are pinned, checksummed, and reversible: uninstall removes only what that install added. Home, shed, and work do not share config, secrets, or models, and work data stays on the work Mac. Reviewers run in a clean process. Attestations are evidence. A shed may do more than work. This is not a sandbox replacement, not a multi-agent orchestrator, and not a cloud product.

The longer version is [docs/philosophy.md](docs/philosophy.md).

## Profiles

| | Profile | Models | Machine | Default sandbox |
|---|---|---|---|---|
| 🏠 | `home` | A home inference server and/or `api.anthropic.com`, `api.openai.com` | Personal Mac | `srt` |
| 🛖 | `shed` | Same as home. No company LiteLLM. | Your always-on Linux box | container + squid |
| 💼 | `work` | Company LiteLLM only. The home inference server and the public APIs are refused. | Work Mac | `srt` |

`srt` is [sandbox-runtime](https://github.com/anthropic-experimental/sandbox-runtime): Seatbelt on macOS, bubblewrap on Linux. The work shed, if you turn it on, is Colima on that same Mac. It is not a cloud VM. See [docs/work.md](docs/work.md).

## Quickstart

Pins live in `versions.env` and `mise.toml`. `mise.lock` has the checksums. `just` is one of those pins.

### Work Mac

```bash
brew install mise
mise install
just work
```

`just work` installs the tools, runs `./install.sh --profile work --sandbox srt --prefix ~/.local`, asks the setup questions, and runs `pi-harness doctor --security`. Export `HTTPS_PROXY` and `NODE_EXTRA_CA_CERTS` first if a proxy rewrites TLS.

### Nix

```bash
nix run .#pi-harness -- doctor --repo
```

`programs.pi-harness.enable` in `nix/hm-module.nix` puts git, jq, ripgrep, Node, Python, shellcheck, gitleaks, semgrep, OpenSSH, and just on `home.packages`, plus bubblewrap and socat for `srt`. It does not write `models.json`. `srt` is still installed by `install.sh`. Removing the module is how you uninstall a Nix install. `pi-harness uninstall` does not touch the Nix store.

### From a release

```bash
ver=0.1.0
curl -fsSL -O "https://github.com/DennisvDijk/pi-harness/releases/download/v${ver}/pi-harness-${ver}.tar.gz"
curl -fsSL -O "https://github.com/DennisvDijk/pi-harness/releases/download/v${ver}/SHA256SUMS"
sha256sum -c SHA256SUMS
tar -xzf "pi-harness-${ver}.tar.gz"
cd "pi-harness-${ver}"
./install.sh --profile work --sandbox srt --prefix ~/.local --from-release "$ver"
```

`mise use -g github:DennisvDijk/pi-harness@0.1.0` tracks that release in mise when the GitHub backend can take the tarball. The commands above are the install `pi-harness update` repeats: download, check `SHA256SUMS`, run `install.sh`. On macOS, `shasum -a 256 -c SHA256SUMS` is the same check.

## Daily commands

| Command | What it does |
|---|---|
| `just doctor` | `pi-harness doctor` |
| `just doctor --security` | doctor plus `test/security.sh` |
| `just fix` | `pi-harness doctor --fix` (asks first; `just fix --yes` does not) |
| `just update` | fast-forward `main`, or the latest release if this install came from a tarball |
| `just update --to v0.1.0` | that tag |
| `just status` | version, profile, receipt |
| `just uninstall work` | print the plan |
| `just uninstall work --yes` | delete what this install recorded |
| `pi-harness --version` | the harness release, from `VERSION` |
| `pi-harness activate work` | write `mise.local.toml` so this directory loads the work profile |
| `just docs` | render these docs with glow, or as text if glow is absent |

`./install.sh` still works if you do not have `just`. `--no-deps` skips tools. `--use-mise` forces `mise install`.

## Security

The host runs the gates. Bash cannot push, fetch, or clone; `vcs_push` and the other typed tools can, on a fixed argv, and only onto an `agent/` branch. Reviewers are a second `pi` with a clean environment. Attestations are signed gate records. Details are in [docs/threat-model.md](docs/threat-model.md) and [docs/philosophy.md](docs/philosophy.md).

What the optional tools send off the machine, and what they must not, is in [docs/security.md](docs/security.md). gum, delta, lefthook, shfmt, glow, ntfy, and osv-scanner are exact pins. They are skipped when the binary is absent. `pi-harness activate <profile>` is the mise `[env]` path; `source ~/.pi/profiles/<profile>/env.sh` still works. Neither file holds an API key. ntfy is refused on the work profile. osv-scanner on work stays on the local database.

`pi-harness doctor --security` reruns `test/security.sh`. CI runs that suite. It does not build the container image, start Colima, or call a live model.

## Troubleshooting

`PI_VERSION: unbound variable` from `~/.local/bin/pi-harness` means that copy still thinks the repo root is `~/.local`, so it never read `versions.env`. Re-run `./install.sh --profile work --sandbox srt --prefix ~/.local` from this checkout or from a verified release tarball. The current script looks in `~/.pi/harness`.

Corporate TLS inspection: set `HTTPS_PROXY` and `NODE_EXTRA_CA_CERTS` before `mise install` or `./install.sh`. `pi-harness setup work` can write `NODE_USE_SYSTEM_CA=1` or `NODE_EXTRA_CA_CERTS`. Do not set `NODE_TLS_REJECT_UNAUTHORIZED=0`. `just fix` removes that line if it is in the work `env.sh`.

An older `pi` earlier on `PATH` fails the pin check. `just fix` installs Pi 1.8.0 into the prefix. `~/.pi/profiles/<profile>/env.sh` puts that `bin` first. Source it, or let `just fix` add the source line to `~/.bashrc`.

## Versioning

`VERSION` is the harness semver. `pi-harness --version` and `doctor` print it. `install.sh` records it. `just release 0.1.1` bumps `VERSION` and `CHANGELOG.md`, commits, and pushes an annotated tag. [`.github/workflows/release.yml`](.github/workflows/release.yml) runs the tests, builds `pi-harness-<version>.tar.gz` and `SHA256SUMS`, attests the files, and publishes the GitHub release. Notes are the matching section of `CHANGELOG.md`.

## Development

```bash
npm ci --ignore-scripts
just lint
just test
```

`just test` is what CI runs after `just --list`.

## Docs

- [Philosophy](docs/philosophy.md)
- [Tool security](docs/security.md)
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
