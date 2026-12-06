# Work profile

The work Mac cannot reach the home inference server or the personal Linux box. The only model is the company LiteLLM gateway, with Entra in front of it. `profiles/work/models.json` has one provider. Doctor fails if a home inference server or api.anthropic.com / api.openai.com host appears.

Keys:

- Interactive `srt`: `apiKey` is `!security find-generic-password -s pi-work-litellm -w`. The shell cannot run that command (the guard blocks it). Pi's own provider layer can.
- An `az account get-access-token` variant belongs in a separate models file you keep out of git, still under `~/.pi/profiles/work/`. The shell cannot mint tokens either.
- Inside Colima, the agent container's models point at `http://gateway:8080/company` with apiKey `injected`. The real token is a file mounted only on the gateway service. Refresh it on the host; do not put it in the worktree.

Corporate TLS inspection: `NODE_USE_SYSTEM_CA=1` or `NODE_EXTRA_CA_CERTS`. Never `NODE_TLS_REJECT_UNAUTHORIZED=0`. See `profiles/work/proxy.env.example`.

Remotes: github.com and gitlab.com are denied until you replace `deniedRemoteSubstrings` / `allowedRemoteSubstrings` with the company host. Placeholders that still say `REPLACE-` do not count as an allow.

## Few commands

```bash
./install.sh --profile work --sandbox srt --prefix ~/.local
source ~/.pi/profiles/work/env.sh
# edit ~/.pi/profiles/work/agent/models.json — company host only
pi-harness doctor --security
```

That is the supported default. It needs no admin and no Docker.

## Local shed, still on this Mac

```bash
brew install colima docker
./install.sh --profile work --sandbox colima --prefix ~/.local
source ~/.pi/profiles/work/env.sh
pi-harness shed up
```

LaunchAgent: `sandbox/work-shed/dev.dennis.pi-harness.shed.plist`. It starts when the graphical session starts.

Parallel agents: one worktree, one `COMPOSE_PROJECT_NAME`, one gateway secret, the work allowlist (`container/egress/allowlist.work.txt`). No personal Tailscale, no home inference server, no NAS.

What IT has to allow, if you want the shed rather than only Seatbelt:

- A user-space VM (Apple Virtualization.framework via Colima). Not Docker Desktop.
- Outbound HTTPS to the company LiteLLM host and the company git host, possibly via the existing proxy.
- The corporate root CA in the user trust store, or a PEM you already have.
- `sandbox-exec` / a local proxy port, if they review Seatbelt as well.

What you should not ask for: a cloud VM, Dev Box, or Codespaces. Those were considered and rejected. Work stays on the work Mac.
