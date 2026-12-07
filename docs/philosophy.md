# Philosophy

The harness is a set of host rules around [Pi](https://github.com/earendil-works/pi). The model proposes edits and commands. The host decides what is allowed to happen, and what counts as done.

## Trust is enforced by the host

A green run is not "the model said it was done." `agent_before_settle` runs the quality gate on the host. Exit 2 sends the failure back and the run continues. After repeated failures the gate stops blocking and says the work is not done. Bash cannot `git push`, `git fetch`, `git clone`, `gh`, or `glab`. Those go through `vcs_push`, `vcs_fetch`, `vcs_clone`, and `mr_open`, which build a fixed argv and check policy. The model does not get a switch to turn that off.

## Least privilege, widened on purpose

The default sandbox is `srt`: Seatbelt on macOS, bubblewrap on Linux. No admin, no Docker. The container profile is stronger: the agent has no key file, and `container/gateway/inject.py` is the only process that adds the credential. Network is an allowlist. IP literals are denied before any allow. `unsandboxedCommands` is ignored unless you set `PI_TRUST_UNSANDBOXED_OPT_IN=1`. A wider sandbox is a choice you make, not the starting point.

## Reversible

Pushes are limited to an `agent/` branch prefix. Force and `main` are refused. The extension can checkpoint. `install.sh` backs up files it replaces under `~/.pi/backup-harness-*` and does not delete those backups. Uninstall removes only the tools and files that install recorded. Sessions and the work keychain stay unless you pass a flag. A prefix install can be taken off the machine without touching your repos or a project's `.pi/`.

## Separate contexts

`home`, `shed`, and `work` do not share a config directory, a keychain item, or a model host. Work uses only the company LiteLLM gateway. The home inference server and the public APIs are refused there. Home and the shed do not use the company gateway. Work repositories stay on the work Mac. The shed is a personal machine on your tailnet, not a place for work code.

## Independent review

Reviewers are separate `pi` processes: `--no-extensions`, only the trust extension, no skills, no `AGENTS.md`, and an environment without tokens or `SSH_AUTH_SOCK`. The adversary runs in a throwaway worktree. Attestations are signed evidence of a gate record (`ssh-keygen -Y sign`). They are not a claim that the model was honest.

## Local-first

State lives outside the repo (`PI_HARNESS_STATE_DIR`). The work shed, if you turn it on, is Colima on that same Mac. It is not a cloud VM, Dev Box, or Codespaces. There is no multi-agent orchestrator in this repo. One profile, one machine, one set of gates.

## Reproducible installs

Pins live in `versions.env` and `mise.toml`, and `mise.lock` records checksums. `install.sh` checks npm integrity or sha256 before it writes a tool it fetched itself. Releases are an annotated tag, a sorted tarball, `SHA256SUMS`, and a build-provenance attestation. `pi-harness update` fast-forwards or fetches a tag. It refuses a dirty tree and a non-fast-forward pull.

## Autonomy is per profile

Work is the strict profile: company models only, waiver off, attestation required, sandbox required. Home can ask before a waiver. The shed can run the container profile and keep sessions with herdr or tmux, and it still cannot see work data. More room is something you grant to a profile. It is not the default for work.

## What this is not

- Not a replacement for the sandbox. `srt` and the container are the sandbox. The harness is the policy around them.
- Not a multi-agent orchestrator. Delegate and reviewers are separate processes with a clean environment, not a fleet.
- Not a cloud product. Nothing here starts a VM you do not already run on your own machine.
