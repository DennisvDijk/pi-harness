# Threat model

Security is the default. Anything weaker is an explicit opt-in (`PI_TRUST_UNSANDBOXED_OPT_IN`, `PI_BWRAP_NET`, `PI_GATE_WAIVER=ask`, install-phase egress).

## Assets

- Source and credentials of the repo under work.
- Model keys and VCS tokens.
- The gate result that a later CI job might trust.
- On the personal shed: the tailnet, and whatever else is on that LAN.

## Adversaries

- A prompt injected from a repo file, a web page, or a tool result.
- A malicious dependency or a formatter plugin the agent just wrote.
- The agent itself, following those instructions with the user's uid.

We do not claim a defence against a kernel exploit in the host, or against a person who already has the host keychain.

## Both profiles

| Threat | Control | Residual |
|---|---|---|
| Prompt injection | Sandbox, default-deny egress, typed VCS, reviewers started with `--no-context-files` so `AGENTS.md` in an untrusted repo is not loaded into the child. The parent Pi still loads project instructions when the project is trusted. | The model can still be talked into a bad edit inside the worktree. Gates and reviewers catch some of that. They are not a proof. |
| Malicious dependency | Runtime egress does not include package registries. `pi-harness phase install` is opt-in and must be turned back off. `npm --ignore-scripts` on install. Versions and integrity pins in `versions.env`. | A dependency already in the worktree runs when tests run. Tests run inside the sandbox, so they get the sandbox's filesystem and network, not a raw host. |
| Exfiltration | Allowlist proxy (srt or squid). Squid denies IP literals before any allow, because `dstdomain` reverse-looks-up IP targets. No SSH agent in the sandbox. Delegate children drop `*_TOKEN`, `*_KEY`, `SSH_AUTH_SOCK`. | An allowlisted host can still receive data. Keep the list short. The model provider sees the prompt. |
| Credential theft | Keychain and `az account get-access-token` are blocked in bash. Container keys are mounted only on `gateway`, which discards the agent's `Authorization` header and sets its own. `vcs_*` builds argv on the host. | The Pi process itself can read the keychain command in `models.json`. That process is outside `srt`. On a high bar, run the container or Colima profile so the key is not in the agent container. |
| Sandbox escape | `srt` is the light tier (Seatbelt or bubblewrap via Anthropic's runtime). `bwrap-run.sh` is a second Linux backend with no network by default. Colima / Apple `container` / gVisor (`container/compose.gvisor.yaml`) are heavier tiers. | Seatbelt and bubblewrap are not a kernel boundary. A bug in `srt` or a user-namespace escape is in scope for the VM tier, not for `srt`. |
| Gate tampering | State lives outside the repo and outside `.git`. Waiver files are ignored unless a person confirms, and ignored entirely when `PI_GATE_WAIVER=off`. Attestations are signed with an SSH key that must not live in the repo. | Unsigned attestations are not evidence. Set `PI_ATTEST_REQUIRED=1` (work and shed do) and verify in CI with `core/verify-attest.sh`. |
| Persistence | The agent cannot write its extension, skills, or `core/` through the sandbox deny list. The container entrypoint restores `agent/` from the image on every start. | The owner of the files can `chmod` them. A Nix install is read-only in the store. |

## Personal (home and shed)

- Models are home inference server vLLM and/or `api.anthropic.com` / `api.openai.com`. Company LiteLLM hosts are a policy violation (`profiles/home`, `profiles/shed`).
- The shed is reachable through Tailscale only. Do not advertise subnet routes. Tag the node `tag:pi-shed`. SSH via Tailscale SSH, `AllowAgentForwarding no`. No public port.
- Lateral movement: the container network is internal except through squid. The host is still on the LAN. Do not mount the NAS into the agent container. Do not run work repos here.
- herdr and mosh keep sessions. They are not an auth boundary. Tailscale ACLs are.

## Work

- The only model provider is the company LiteLLM gateway. home inference server, `api.anthropic.com` and `api.openai.com` are forbidden by `profiles/work/profile.json`. Doctor fails the install if `models.json` disagrees.
- Work data stays on the work Mac. There is no Azure VM, Dev Box, or Codespaces path in this repo.
- The shed, if you turn it on, is Colima on that Mac (or Apple `container` on macOS 26). The corporate proxy and CA are configured with `NODE_USE_SYSTEM_CA` or `NODE_EXTRA_CA_CERTS`. Squid can chain to the corporate proxy via `container/egress/conf.d/`.
- GitHub.com and gitlab.com are denied remotes until you replace that list with the company host you actually use. A placeholder `REPLACE-` entry does not silently allow a company remote; configure it.

## What we do not promise

A green gate is as strong as the tests. Reviewers are models. Mutation testing is opt-in (`.pi/mutation.sh`, or `PI_MUTATION=required`). `pass^k` is described in `evals/README.md` and is not run in CI.
