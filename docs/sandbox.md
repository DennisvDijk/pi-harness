# Sandbox backends

`PI_SANDBOX` selects the boundary. The trust extension remains the policy point on every tier.

| Backend | Boundary | Default for | Admin | Network | Notes |
|---|---|---|---|---|---|
| `srt` | Seatbelt on macOS, bubblewrap on Linux, via `@anthropic-ai/sandbox-runtime` | Work Mac, home Mac | No | Domain allowlist through its local proxy | Lightest. Not a kernel boundary. Pin in `versions.env`. |
| `bwrap` | `sandbox/bwrap-run.sh` | Linux when you want a small wrapper instead of srt | No, if user namespaces work | Off unless `PI_BWRAP_NET=1` | Tested in `test/security.sh` when user namespaces are available. |
| `container` | Hardened compose + squid + inject gateway | Personal shed | Docker or Podman | Default-deny allowlist, IP literals denied | `PI_TRUST_SANDBOX=off` inside, because the container is the boundary. gVisor: `container/compose.gvisor.yaml`. |
| `colima` | One Lima VM (vz, Rosetta) and a compose project per worktree | Work shed, when IT allows a VM | Homebrew usually wants an admin the first time | Same squid profile | Not a microVM per agent. No Docker Desktop. |
| Apple `container` | A lightweight VM per container (macOS 26, Apple silicon, Apache-2.0) | Optional stronger work shed | The signed installer writes `/usr/local` | You point the VM at a host squid; there is no Compose | Best per-agent VM on a new Mac. Not the default, because of the OS and admin requirements. |
| `sbx` | Docker Sandboxes, microVM, `--clone` | Personal Mac if you accept a Docker account | No Docker Desktop | Kit allowlist in `container/sbx/spec.yaml` | `spec.work.yaml` is company LiteLLM only. Personal spec has no company host. |
| `openshell` | NVIDIA OpenShell, Landlock | home inference server / lab | NVIDIA stack | Per-binary policy | Personal `run.sh` attaches home inference server only. `PI_PROFILE=work` attaches the company provider instead. |
| Tart | Full Virtualization.framework VM | Not the default | `brew` | You build it | The openai/tart repo is not under an OSI license we are willing to depend on. Documented so it is a conscious choice. |

`unsandboxedCommands` in `sandbox.json` is ignored unless `PI_TRUST_UNSANDBOXED_OPT_IN=1`.

Host mounts for the container profile are the task worktree plus read-only overlays of that same worktree's skills, tools and git hooks. No Docker socket, no SSH agent, no home directory.
