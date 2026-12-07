# Security of the optional tools

These tools are pins in `mise.toml` and `mise.lock`. Each one is optional: if the binary is missing, the harness keeps the previous behavior. None of them may open a plaintext HTTP path or turn certificate checks off.

Work data stays on the work Mac. Home and shed do not receive it.

## gum

`gum` draws the setup questions and reads the LiteLLM key with `--password`. The key goes to the macOS keychain item `pi-work-litellm`, or it is refused when that keychain is missing. It is not written to `models.json`, `env.sh`, or `profile.env`. Without `gum`, setup uses the existing hidden `read`. Nothing is sent off the machine.

## mise `[env]`

`pi-harness activate <profile>` writes `mise.local.toml` in the current directory. mise loads it on entering that directory, which replaces `source ~/.pi/profiles/<profile>/env.sh`. The file points at `profile.env`, which has the same non-secret variables as `env.sh` (profile paths, sandbox, `GIT_PAGER`). `_.path` adds the prefix `bin`.

Tokens are not copied into either file. The work API key stays a keychain lookup inside `models.json` (`security find-generic-password`). Doctor fails if `env.sh` or `profile.env` contains an assignment that looks like a key, token, or password. `mise.local.toml` is listed in `.git/info/exclude` so a checkout does not commit it.

## delta

`core/diff-pager.sh` is `GIT_PAGER`. Setup diffs and `git diff` use delta when it is on `PATH`, and `cat` when it is not. The diff stays on the machine.

## lefthook, gitleaks, shellcheck, shfmt

`lefthook.yml` is a local pre-commit hook: `gitleaks protect --staged`, `shellcheck`, and `shfmt -d`. A missing binary is skipped. There is no remote hook source and no upload. `lefthook install` only writes `.git/hooks` in a checkout. The harness does not run `lefthook self-update`, so the mise pin stays in force.

## Renovate

Renovate runs as `.github/workflows/renovate.yml` on a weekly schedule or `workflow_dispatch`. The action is `renovatebot/github-action` pinned by commit SHA (`RENOVATE_ACTION_SHA` in `versions.env`). The token is the workflow `GITHUB_TOKEN`. The job may write contents and open pull requests. It has no packages permission, no id-token, and no `RENOVATE_TOKEN`.

`renovate.json` enables only `github-actions` (workflow SHAs) and a regex manager whose files are `versions.env`, `mise.toml`, and `mise.lock`. Other paths, including `package.json`, are ignored. Lookups that are not named in `packageRules` stay disabled. Minor and patch updates may automerge only through GitHub auto-merge after the `test` check is green. Major updates set `automerge` to false.

After a pin change, `core/renovate-relock.sh` runs `mise lock` when mise is already on `PATH`. That refreshes checksums. It does not weaken mise's trust policy.

The npm package `renovate@45.20.1` is not in `mise.toml`. `mise lock` refused its dependency tree: `@yarnpkg/libzip@3.2.2` has weaker trust evidence than an earlier release. That exclusion was not added. The action SHA is the pin.

## osv-scanner

`doctor --security` and CI run `core/osv-scan.sh`. High and critical findings fail. Lower findings are printed and do not fail the command. If the binary is missing, doctor warns and continues.

On the work profile the arguments are `scan source --offline --offline-vulnerabilities`. There is no `--download-offline-databases` and no second attempt against the API. A missing local database is a failure, not a fallback. Copy a database that was downloaded on a machine that is allowed to fetch it. The work Mac does not send the dependency inventory to deps.dev or osv.dev.

CI is not the work Mac. There the same script uses the HTTPS API, then applies the same severity gate.

## ntfy

ntfy is for home and shed. `pi-harness notify <profile> <agent>` reads `~/.pi/profiles/<profile>/ntfy.url` and a token from the keychain item `pi-harness-ntfy` (`security` on macOS, `secret-tool` on Linux). The token is never written to a file. The URL must be `https://` on a Tailscale name (`*.ts.net` or an address in `100.64.0.0/10`), with no userinfo and no query string. `curl` uses `--proto '=https' --tlsv1.2` and the system or corporate CA bundle. It does not pass `-k`.

The official ntfy phone app does not decrypt age or libsodium message bodies, so the harness does not pretend the body is end-to-end encrypted. The body is `agent NAME needs input id=<uuid>`. The task text stays on the machine. The id is appended to `~/.local/state/pi-harness/<profile>/notify-ids` (mode 600) so you can match the phone to the local session.

Doctor fails when the work profile has `NTFY_URL`, `NTFY_TOKEN`, `NTFY_PASSWORD`, `PI_NTFY`, or `~/.pi/profiles/work/ntfy.url`. The public service is refused.

`sandbox/ntfy/server.yml` is the home-side server shape: `listen-http` empty, `listen-https` on a Tailscale address, `auth-default-access: deny-all`, Tailscale certificates, `behind-proxy: false`. Replace `100.64.0.1` with this host's Tailscale address. Do not bind every interface.

## glow

`just docs` renders the README and the docs with glow. Without glow it prints the same files as text. Nothing is uploaded.
