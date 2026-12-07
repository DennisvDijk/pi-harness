# Work profile

The work Mac cannot reach the home inference server or the personal Linux box. The only model is the company LiteLLM gateway, with Entra in front of it. `profiles/work/models.json` has one provider. Doctor fails if that server or api.anthropic.com / api.openai.com appears.

Keys:

- Interactive `srt`: `apiKey` is `!security find-generic-password -s pi-work-litellm -w`. The shell cannot run that command (the guard blocks it). Pi's own provider layer can.
- An `az account get-access-token` variant belongs in a separate models file you keep out of git, still under `~/.pi/profiles/work/`. The shell cannot mint tokens either.
- Inside Colima, the agent container's models point at `http://gateway:8080/company` with apiKey `injected`. The real token is a file mounted only on the gateway service. Refresh it on the host; do not put it in the worktree.

Corporate TLS inspection: `NODE_USE_SYSTEM_CA=1` or `NODE_EXTRA_CA_CERTS`. Never `NODE_TLS_REJECT_UNAUTHORIZED=0`. See `profiles/work/proxy.env.example`.

Remotes: github.com and gitlab.com are denied until you replace `deniedRemoteSubstrings` / `allowedRemoteSubstrings` with the company host. Placeholders that still say `REPLACE-` do not count as an allow.

## Few commands

```bash
brew install mise
# If the company proxy rewrites TLS, export HTTPS_PROXY and NODE_EXTRA_CA_CERTS first.
mise install
just work
```

`just work` runs `mise install`, `./install.sh --profile work --sandbox srt --prefix ~/.local`, `pi-harness setup work`, and `pi-harness doctor --security`. Without mise, `./install.sh` still installs the pins from `versions.env` and checks the checksums. `--no-deps` skips tools. herdr is in `mise.toml` as a lazy tool and is not installed by `mise install`. `just` itself is pinned in `mise.toml`.

Inside a work checkout, `pi-harness activate work` writes `mise.local.toml` so mise sets the profile env. That replaces `source ~/.pi/profiles/work/env.sh`. The file has no API key. ntfy is not available on this profile: doctor fails if it is configured. `doctor --security` runs osv-scanner offline and does not send the dependency list off this Mac. See [security.md](security.md).

`pi-harness setup work` writes `~/.pi/profiles/work/agent/models.json` and `profile.json`. It asks for the LiteLLM base URL, the model names, and the company git host (`allowedRemoteSubstrings`). The API key is hidden input and goes to the macOS keychain item `pi-work-litellm`. It is not written to disk. The wizard can set `NODE_USE_SYSTEM_CA=1` or `NODE_EXTRA_CA_CERTS`. It will not set `NODE_TLS_REJECT_UNAUTHORIZED=0`. It shows a diff and keeps a backup under `~/.pi/backup-setup-*`.

Non-interactive:

```bash
printf '%s\n' "$LITELLM_KEY" | pi-harness setup work --yes --key-stdin \
  --litellm-url https://litellm.example.internal \
  --models company-model \
  --git-host gitlab.example.internal \
  --ca system
```

`pi-harness doctor --fix` installs a missing or old tool, puts the pinned `pi` on `PATH` when an older one is in front, restores harness files from the clone, and offers to source `env.sh` from the shell rc. `pi-harness update` fast-forwards `main` in a git install, or downloads a release tarball and checks `SHA256SUMS` for a release install. `--to vX.Y.Z` selects a tag. A dirty tree or a non-fast-forward pull stops a git update.

That is the supported default. It needs no admin and no Docker. Work files stay on this Mac. Uninstall removes only what this install recorded, including mise tool versions it installed and not ones you already had.

## Local shed, still on this Mac

```bash
./install.sh --profile work --sandbox colima --prefix ~/.local
source ~/.pi/profiles/work/env.sh
pi-harness shed up
```

Colima and Docker are installed only for this sandbox, and only when Homebrew is already on the Mac. Without Homebrew, install.sh prints `brew install colima docker` and does not try to fetch them.

LaunchAgent: `sandbox/work-shed/dev.dennis.pi-harness.shed.plist`. It starts when the graphical session starts.

Parallel agents: one worktree, one `COMPOSE_PROJECT_NAME`, one gateway secret, the work allowlist (`container/egress/allowlist.work.txt`). No personal Tailscale, no home inference server, no NAS.

What IT has to allow, if you want the shed rather than only Seatbelt:

- A user-space VM (Apple Virtualization.framework via Colima). Not Docker Desktop.
- Outbound HTTPS to the company LiteLLM host and the company git host, possibly via the existing proxy.
- The corporate root CA in the user trust store, or a PEM you already have.
- `sandbox-exec` / a local proxy port, if they review Seatbelt as well.

What you should not ask for: a cloud VM, Dev Box, or Codespaces. Those were considered and rejected. Work stays on the work Mac.

## Uninstall

From a checkout of this repo:

```bash
./install.sh --uninstall --profile work --prefix ~/.local
./install.sh --uninstall --profile work --prefix ~/.local --yes
```

The first command is the plan. Pass `--yes` to delete `~/.pi/profiles/work` (the agent dir, `profile.json`, `sandbox.json`, `env.sh`) and, if home and shed are not installed, `~/.pi/harness`, `~/.local/bin/pi-harness`, and `~/.local/state/pi-harness`.

Sessions in `~/.pi/profiles/work/sessions` stay unless you pass `--purge-sessions`. The keychain item `pi-work-litellm` stays unless you pass `--purge-secrets`. Backups in `~/.pi/backup-harness-*` stay. `--restore` copies back files that install replaced (for example a previous `AGENTS.md` or `settings.json`). Nothing outside the paths install.sh wrote is removed: not your repos, not a project's `.pi/`, not `~/.pi/agent` if you still have that directory.

If this install is older than the receipt file, the pinned `pi` under `~/.local` is left installed. Remove it yourself only when you know nothing else uses it:

```bash
npm uninstall -g --prefix ~/.local @earendil-works/pi-coding-agent
```

After a current `install.sh`, this does the same thing with the checkout gone:

```bash
pi-harness uninstall --profile work --prefix ~/.local --yes
```

Nix/home-manager is not how the work Mac is installed. If you did use it, remove `programs.pi-harness` and switch. The command will not edit the Nix store.
