# Integrations

Prefer MCP servers (`pi mcp`, ideally behind your LiteLLM gateway) for external systems.
Put a small CLI wrapper here only when MCP is not available. Wrappers read; writes to shared
systems need a human (the guard blocks mutating glab/gh calls already).
