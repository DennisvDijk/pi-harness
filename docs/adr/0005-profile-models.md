# ADR 0005: Model providers do not cross profiles

Work can reach only the company LiteLLM gateway. Home and the personal shed cannot reach it, and do not list it. The home inference server is personal. Direct Anthropic and OpenAI keys use `pi-home-*` keychain items. The company key uses `pi-work-litellm`. `core/profile-policy.sh` fails the combination the other way around, and doctor runs that check.

Inside a container the agent never sees the key. `container/gateway/inject.py` is the only process with the secret file.
