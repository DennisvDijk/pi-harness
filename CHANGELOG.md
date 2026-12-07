# Changelog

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
