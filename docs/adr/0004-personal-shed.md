# ADR 0004: Personal shed on the tailnet

The personal always-on machine is a Linux box on the tailnet, reached with Tailscale, herdr (or tmux) and mosh. Models are a home vLLM server and direct provider APIs. Company LiteLLM is out of policy. Work repositories are out of policy. No subnet routing, no public inbound, tag `tag:pi-shed`. The phone is a client, not a place where the agent runs.
