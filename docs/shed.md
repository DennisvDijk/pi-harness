# Personal shed

An always-on machine on your tailnet, in the sense of DHH's note of 4 October 2026: the agents run there, and the laptop and the phone attach. herdr (Apache-2.0, https://herdr.dev, `herdrdev/herdr`) keeps the session after the client detaches. mosh survives a network change. Moshi is a phone client for that, not part of this repo. tmux is the fallback if you will not install herdr.

This profile is personal. Models are the home inference server (vLLM) and/or direct provider APIs. The company LiteLLM gateway is not configured and is rejected by `profiles/shed`. Do not clone work repositories here.

## Setup

```bash
./install.sh --profile shed --sandbox container --prefix ~/.local
source ~/.pi/profiles/shed/env.sh
# edit models: REPLACE-home-inference, and keychain services pi-home-anthropic / pi-home-openai
loginctl enable-linger "$USER"    # user services survive logout
```

Copy `deploy/shed/pi-harness-queue.service` into `~/.config/systemd/user/` and point `ExecStart` at the runner you want. Queue files live under `$PI_HARNESS_STATE_DIR/shed/queue` (`pi-harness queue add "task"`).

Tailscale:

- Tag the node `tag:pi-shed`.
- ACL: your user devices may SSH to `tag:pi-shed`. `tag:pi-shed` may not SSH to the rest of the tailnet.
- Do not use `--advertise-routes`.
- `AllowAgentForwarding no` in sshd, or use Tailscale SSH only.
- No port published on the LAN.

Notify the phone with `NTFY_URL=http://<tailnet-host>/pi-harness`. The extension posts the word "ready" and the profile name. It does not post diffs.

Egress from the agent container is squid. Put the home inference server hostname in `container/egress/allowlist.txt`. Do not put the company proxy there.

## Sessions

```bash
herdr                          # or tmux new -s pi
# one worktree and one compose project per agent
git worktree add ../agent-a HEAD
WORKSPACE_DIR=$PWD PI_PROFILE=shed docker compose -f container/compose.yaml run --rm pi
```

The merge-ready report and the signed attestation are what you read from the phone, not the diff.
