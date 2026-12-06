# ADR 0002: SSH-signed attestations

Gate state and attestations live outside the repo (`PI_HARNESS_STATE_DIR`). `core/attest.sh` writes a JSON document and, when `PI_ATTEST_KEY` is an SSH private key that is not inside the repo, signs those bytes with `ssh-keygen -Y sign -n pi-harness`. CI uses `core/verify-attest.sh`.

SSH signing now, rather than sigstore. A single operator can hold the key. A team can switch to sigstore later without changing the document. The signature covers the file as written. Editing the file after signing fails verification. An unsigned file is not evidence. Work and shed set `PI_ATTEST_REQUIRED=1`.
