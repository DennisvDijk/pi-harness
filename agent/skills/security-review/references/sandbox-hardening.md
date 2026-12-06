# Agent and container hardening checklist

- Process isolation: the agent runs in a container or microVM, not directly on a workstation
  with production credentials. Inside it, shell commands are sandboxed again where possible.
- Filesystem: instructions, skills and tools mounted read-only; only working data (tasks, memory,
  artifacts, the repo) writable. No host home directory, no Docker socket.
- Identity: no long-lived cloud or Git credentials inside; model access through a gateway with a
  scoped virtual key; Git tokens read-only unless pushing is the task.
- Network: egress allowlist (model gateway, package registries, your Git host); everything else denied.
- Runtime: non-root user, `no-new-privileges`, all capabilities dropped, read-only root filesystem,
  resource limits (CPU, memory, pids).
- Supply chain: pinned image digests and package versions, install scripts disabled, signed images.
- Observability: tool calls and model calls traced (without secrets); alerts on denied actions.
- Recovery: workspace under Git; snapshots before autonomous runs.
