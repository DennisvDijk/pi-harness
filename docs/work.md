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
git clone https://github.com/DennisvDijk/pi-harness.git
cd pi-harness
# If the company proxy rewrites TLS, export HTTPS_PROXY and NODE_EXTRA_CA_CERTS first.
./install.sh --profile work --sandbox srt --prefix ~/.local
source ~/.pi/profiles/work/env.sh
security add-generic-password -s pi-work-litellm -a "$USER" -w
```

Then edit two files and run doctor:

- `~/.pi/profiles/work/agent/models.json`: replace `REPLACE-litellm.example.internal` and `REPLACE-company-deployment` with the company host and model id.
- `~/.pi/profiles/work/profile.json`: set `allowedRemoteSubstrings` to the company git host and remove that host from `deniedRemoteSubstrings`.

```bash
pi-harness doctor --security
```

That is the supported default. It needs no admin and no Docker. `install.sh` installs Pi, srt, ripgrep, gitleaks, semgrep, and shellcheck into `~/.local` when they are missing or older than the pins in `versions.env`, and a user-space Node or Python when the system one is missing or too old. git and jq are installed the same way when they are missing (Homebrew on macOS, otherwise a pinned jq binary; git still needs the Xcode command line tools or Homebrew). A tool that is already new enough is left alone, and uninstall removes only what this install recorded.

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
