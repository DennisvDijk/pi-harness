# Contributing

Keep changes small and covered by `bash selftest.sh ./core`. Security behaviour belongs in `test/security.sh`, not only in a prompt.

- Pin versions in `versions.env`. Install with `npm --ignore-scripts`.
- Do not add a model host to the wrong profile. `core/profile-policy.sh` is the check.
- Do not put a secret in a JSON file, a fixture, or an audit event.
- A new sandbox backend needs a row in `docs/sandbox.md` and a test that shows an escape or an exfiltration attempt failing.
- The Dutch design in `docs/design.md` is historical. Change the English README and an ADR when a decision changes.

`pi-harness doctor --repo` should pass before you open a PR. GitHub Actions runs the selftest, the seeded evals, and the doctor.
