# Changelog

## 0.2.0 - 2026-12-07

Optional tools stay out of the way when they are not installed. New network paths are TLS or Tailscale, and the work profile does not gain a notification channel or an online dependency lookup.

### Added

- `gum` for setup prompts and a hidden API key, with the old prompts when it is absent.
- `mise` `[env]` via `pi-harness activate`, so a project directory loads the profile without a manual `source`. The env files hold no tokens.
- `delta` as the diff pager for setup and for `git diff` under the profile env.
- `lefthook` pre-commit hooks for gitleaks, shellcheck, and shfmt. They run locally.
- Self-hosted Renovate on `GITHUB_TOKEN`. It only opens updates for the pin files and action SHAs. Majors do not automerge.
- `osv-scanner` in CI and `doctor --security`. The work profile uses the offline database and does not call the API.
- ntfy for home and shed only: Tailscale HTTPS, a keychain token, and a content-free body. Doctor fails if work enables it.
- `just docs` uses glow when it is installed.

## 0.1.0 - 2026-12-07

The harness decides when a change is done. Trust is enforced on the host, by gates and typed tools the model cannot switch off, not by a promise from the model. Profiles stay separate, installs are pinned and reversible, and a shed may do more than work.

### Added

- Trust harness for Pi 1.8.0: host gates, typed `vcs_*` tools, attestation, and separate home, shed, and work profiles.
- `srt` by default, with container, bubblewrap, and a local Colima shed when you ask for it. No cloud VM.
- `install.sh` for a user-level prefix, plus a Nix package and home-manager module.
- `pi-harness doctor` and `doctor --security`.
- README, threat model, and the design notes.
- Neutral name for the home inference server, so work and personal configs do not share a host name.
- `pi-harness doctor` after `install.sh --prefix`, by finding `~/.pi/harness` instead of the prefix.
- Uninstall that removes only what that install recorded. Sessions, backups, and the work keychain stay unless you ask.
- Install of missing pinned tools (srt, ripgrep, gitleaks, semgrep, shellcheck, jq, Node, Python) with checksums.
- `mise.toml` with the same pins, `pi-harness setup`, `doctor --fix`, and `update`.
- `justfile`, `mise.lock`, this version, and a release tarball with `SHA256SUMS` and build provenance.

### Fixed

- `PI_VERSION: unbound variable` when `~/.local/bin/pi-harness` treated the prefix as the repo root and never loaded `versions.env`. It now reads `~/.pi/harness`.
- Doctor no longer crashes when an older `pi` is earlier on `PATH`. `doctor --fix` installs the pin into the prefix.
