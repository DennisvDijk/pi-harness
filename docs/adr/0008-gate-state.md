# ADR 0008: Waivers and gate state

An agent-written `.pi/gate-waiver` is not a pass. In interactive home (`PI_GATE_WAIVER=ask`) the extension asks `ctx.ui.confirm` and only then sets `waiverApproved` on the gate input. Work, shed and the container set `PI_GATE_WAIVER=off`, which ignores the file even if something sets `PI_GATE_WAIVER_APPROVED`.

`state_dir` in `core/lib.sh` refuses a directory inside the repo or inside `.git`. The extension passes fingerprints in (`stateMode=external`) and writes the result on the host, so a sandboxed test run cannot update the fingerprint. The old `.git/agent-harness` path is denied to the shell and is never read.
