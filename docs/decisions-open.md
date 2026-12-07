# Open decisions

From the research notes of 6 December 2026, with a recommendation on each. Items Dennis has already settled are marked closed.

1. **Attestation keys.** Recommendation: SSH signing on the host (`PI_ATTEST_KEY`). Sigstore or cosign only if a team needs keyless CI. Closed enough to ship; the mechanism is in `core/attest.sh`.
2. **Work sandbox.** Recommendation: start with `srt` plus typed VCS tools. Ask IT for Colima (VZ) in parallel, not for Docker Desktop. Apple `container` when the Mac is on macOS 26 and an admin can install it. **Closed: no cloud VM, no Dev Box, no Codespaces.**
3. **Work model auth.** Recommendation: company gateway with a per-user virtual key in the work keychain (`pi-work-litellm`). Try `az account get-access-token` only if the tenant has disabled keys, and keep that command out of the agent shell (it already is). Do not add `pi-foundry-auth` until someone has read that release. **Closed: the provider is company LiteLLM only. The home inference server is not reachable from work.**
4. **Official Pi kits vs these profiles.** Recommendation: keep this policy layer. Use `sbx`'s official flow and OpenShell's `--from pi` as a base image when you next rebuild, and keep our allowlists and the inject gateway on top. Not blocking.
5. **Personal models.** **Closed: a home inference server (vLLM) and/or direct provider APIs. No company LiteLLM. A self-hosted inject gateway on the shed is optional and already in `container/gateway/`.**
6. **Mutation testing in the default full gate.** Recommendation: leave it opt-in (`.pi/mutation.sh` or `PI_MUTATION=required`) so a laptop without mutmut does not go red. Revisit after the seeded-bug evals have a model.
7. **pass^k in CI.** Recommendation: do not. It needs a paid or local model and it flakes. Run it by hand on the shed when you change a prompt or bump Pi.
8. **OTLP backend.** Recommendation: the audit JSONL is the source of truth. OTLP export is best-effort when `OTEL_EXPORTER_OTLP_ENDPOINT` is set. Do not add a hosted collector to the default install.
