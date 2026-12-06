# ADR 0004: Personal shed on the tailnet

The personal always-on machine is the Ubuntu box and/or the home inference server, reached over Tailscale, with herdr (or tmux) and mosh. Models are local vLLM and direct provider APIs. Company LiteLLM is out of policy. Work repositories are out of policy. No subnet routing, no public inbound, tag `tag:pi-shed`. The phone is a client, not a place where the agent runs.
