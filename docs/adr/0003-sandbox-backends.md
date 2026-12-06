# ADR 0003: Pluggable sandboxes, srt as the light default

One policy extension, several backends. See `docs/sandbox.md`. `srt` is the default on a Mac because it needs no admin. Bubblewrap is the small Linux alternative and is what CI can actually run. Containers, Colima, gVisor, Docker Sandboxes and OpenShell are stronger tiers with the same guard scripts. Unsandboxed bash for git or gh is not a backend. It is an opt-in that defaults off.
