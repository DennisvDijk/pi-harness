# ADR 0006: The work shed is the work Mac

No cloud VM, no Dev Box, no Codespaces. Those were looked at and then dropped: work code stays on the work machine.

Compared for a local isolation layer:

| Option | Per-agent isolation | No admin | License | Apple silicon | Egress we already have | Proxy / CA | Worktree mount | launchd |
|---|---|---|---|---|---|---|---|---|
| `srt` | Process (Seatbelt) | Yes | Apache-2.0 | Native | Its own allowlist proxy | `NODE_USE_SYSTEM_CA` on the host | The repo is the cwd | Not required |
| Colima + Lima vz | One shared Linux VM, a container and network per worktree | Homebrew often needs admin once | MIT (Colima), Apache-2.0 (Lima) | vz + Rosetta | This repo's compose and squid | Squid `cache_peer` plus the CA mount | virtiofs of that worktree only | User agent while logged in |
| Apple `container` | One lightweight VM per container | No. The signed installer writes `/usr/local` | Apache-2.0 | macOS 26+, Rosetta via `--arch amd64` | No Compose. Point the VM at a host squid | Same CA env | A single mount | `container system start` is a system service |
| Tart | One full VM per agent | brew | Not an OSI license on the openai/tart repo | Near-native Virtualization.framework | You rebuild it | You rebuild it | You rebuild it | Possible, heavy |
| Docker Desktop | Shared VM | Usually admin | Paid for larger companies | Good | Compose works | Yes | Yes | Docker's own helper |

Default: `srt`, because it installs with npm into a user prefix and needs nothing else.

Default when a VM is allowed: Colima with `--vm-type vz --vz-rosetta --mount-type virtiofs`. It reuses the tested squid and the inject gateway. It is not a microVM per agent. Say that out loud. Apple `container` is the per-agent VM when the Mac is on macOS 26 and an admin can install it. Tart is not a dependency.

Docker Desktop is not used.
