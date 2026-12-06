#!/usr/bin/env bash
# PreToolUse(Bash): deterministic "never" rules that must hold in every permission mode.
# Auto mode's classifier already judges risk; this is the part that is not a judgment call.
# Matching is on command text (not intent): it catches the forms Claude writes, including
# variants like `git -C . push --force` that a permission rule would miss.
# Registered with onFailure: "block", so a crash here blocks instead of allowing.

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"

CMD=$(jq -r '.tool_input.command // empty')
[ -z "$CMD" ] && exit 0

# Collapse whitespace so multi-line commands match too.
C=$(printf '%s' "$CMD" | tr '\n\t' '  ' | tr -s ' ')
m() { printf '%s' "$C" | grep -Eq -- "$1"; }
SEP='(^|[;&|(]|&&|\|\||\$\(|`) *'

# --- Destroying work or the machine
m "${SEP}(sudo|doas) " && deny_tool "sudo/doas is not allowed from the agent. Ask the user to run it."
m "${SEP}rm +((-[a-zA-Z]+|--[a-z-]+) +)+(/|/\\*|~|~/|\\\$HOME|\\\$HOME/|\\.\\.|\\.\\./|\\*|\\.|\\./)( |;|&|\\||$)" \
  && m "${SEP}rm +((-[a-zA-Z]*[rR][a-zA-Z]*|--recursive|-[a-zA-Z]+|--[a-z-]+) +)*(-[a-zA-Z]*[rR][a-zA-Z]*|--recursive)( |$)" \
  && deny_tool "Recursive force-delete of /, ~, \$HOME, .. or * is blocked. Delete specific paths inside the repo instead."
m "git( +-C +[^ ]+)? +reset +--hard" && deny_tool "git reset --hard destroys uncommitted work. Use 'git stash' or a new worktree instead."
m "git( +-C +[^ ]+)? +clean +-[a-z]*f" && deny_tool "git clean -f deletes untracked files irreversibly. List them with 'git clean -n' and ask the user."
m "git( +-C +[^ ]+)? +checkout +(--|\.)( |$)|git( +-C +[^ ]+)? +restore +(--staged +)?\.( |$)" \
  && deny_tool "Discarding all working-tree changes is blocked. Restore specific files, or stash."

# --- History and remotes
m "git( +-C +[^ ]+)? +push( [^|;&]*)? (--force([^-]|$)|-f( |$)|--mirror|--delete|-d( |$)|\+[^ ]+)" \
  && deny_tool "Force-push, mirror, delete or +refspec pushes are blocked. Use --force-with-lease on your own feature branch only if the user asks."
m "git( +-C +[^ ]+)? +push( +[^ |;&]+)* +([^ |;&]+:)?(refs/heads/)?(main|master|develop|production|prod|release/[^ ]*)( |;|&|\\||$)" \
  && deny_tool "Pushing directly to a protected branch is blocked. Push a feature branch and open a merge request."
if m "git( +-C +[^ ]+)? +push( |$)"; then
  BR=$(git rev-parse --abbrev-ref HEAD 2>/dev/null)
  case "$BR" in main|master|develop|production|prod|release/*)
    deny_tool "You are on protected branch '$BR'. Create a feature branch (or worktree) before pushing." ;;
  esac
fi
# git/gh/glab may run outside the sandbox (sandbox.json unsandboxedCommands), so options that
# make them start another program are blocked: --upload-pack/--receive-pack/--exec run a command,
# --template brings hooks that run during clone, -c/--config can set core.hooksPath/fsmonitor/sshCommand.
m "${SEP}(git|gh|glab)( +[^|;&]*)? +(--receive-pack|--upload-pack|--exec|--template|--config|--separate-git-dir)( |=|$)" \
  && deny_tool "This git option makes git start another program, outside the sandbox. Run the plain command; ask the user if you need this."
m "${SEP}(git( +-C +[^ ]+)? +(clone|ls-remote|submodule)|(gh|glab) +repo +clone)( +[^|;&]*)? +-[uc]" \
  && deny_tool "git clone/ls-remote with -u (upload-pack) or -c (config) can run programs outside the sandbox. Clone plainly and configure inside the sandbox."
m "${SEP}git( +-C +[^ ]+)? +(-c +[^ ]+ +)*config( +--[a-z-]+)* +(core\.(hooksPath|fsmonitor|sshCommand|gitProxy|askPass|pager|editor)|[a-z]+\.[^ ]*\.(command|helper|insteadOf|pushInsteadOf)|credential\.|uploadpack\.|receivepack\.|filter\.)" \
  && deny_tool "This git config key makes git run a program (hooks, fsmonitor, ssh, credential helpers, filters). Ask the user to set it."
m "${SEP}(gh|glab) +(extension|extensions|ext) +(install|upgrade|exec|create)( |$)|${SEP}(gh|glab) +alias +(set|import)( |$)" \
  && deny_tool "gh/glab extensions and aliases add commands that run outside the sandbox with your tokens. Ask the user to install or define them."
m "(--no-verify|HUSKY=0|SKIP=[a-z])" && deny_tool "Bypassing git hooks (--no-verify, HUSKY=0, SKIP=) is blocked. Fix what the hook reports."
m "git( +-C +[^ ]+)? +(filter-branch|filter-repo|update-ref +-d|reflog +expire|gc +--prune=now)" \
  && deny_tool "History rewriting / reflog destruction is blocked. Ask the user."
m "(glab +mr +merge|gh +pr +merge|(glab|gh) +api [^|;&]*/(merge_requests|pulls)/[0-9]+/merge([ ?]|$))" \
  && deny_tool "Merging is a human decision. Report MERGE-READY with evidence and let the user merge."

# --- GitLab/GitHub CLIs run outside the sandbox with your tokens: read-only use only
m "${SEP}(glab|gh) +api( +[^ |;&]+)* +(-X|--method)[ =]*(POST|PUT|PATCH|DELETE)" \
  && deny_tool "Mutating API calls via glab/gh are blocked (they run with your tokens, outside the sandbox). Read-only GET calls are fine."
m "${SEP}gh +api( +[^ |;&]+)* +(-f|-F|--field|--raw-field|--input)( |=)" \
  && deny_tool "gh api with fields sends a POST. Mutating API calls are blocked; read-only GET calls are fine."
m "${SEP}(glab|gh) +(repo +(delete|archive|edit|transfer|rename)|release +(create|delete|upload|edit)|variable +(set|delete|update)|secret +(set|delete)|ci +(run|retry|delete|cancel|trigger)|workflow +(run|enable|disable)|run +(rerun|cancel|delete)|mr +(approve|revoke|close|delete|update)|pr +(close|review|edit|ready)|issue +(close|delete)|label +(create|delete|edit)|auth +(token|status +--show-token)|token +create|deploy-key|ssh-key +(add|delete)|gpg-key)( |$)" \
  && deny_tool "This glab/gh subcommand changes shared state or exposes tokens. Report what should happen and let the user do it."

# --- Remote code execution
m "(curl|wget|iwr|Invoke-WebRequest)[^|;&]*\| *(sudo +)?(ba|z|da|k)?sh( |$)|(ba|z)?sh +<\( *(curl|wget)" \
  && deny_tool "Piping downloaded scripts into a shell is blocked. Download, inspect and pin the script instead."

# --- Production / shared infrastructure: GitOps only
m "${SEP}(terraform|tofu|terragrunt) +(-[^ ]+ +)*(apply|destroy|import|state +(rm|mv|push)|force-unlock|taint)( |$)" \
  && deny_tool "terraform/tofu state-changing commands are blocked. Run 'plan' and open an MR; apply happens in the pipeline."
m "${SEP}kubectl( +[^ |;&]+)* +(apply|create|delete|patch|replace|edit|scale|annotate|label|cordon|drain|taint|set|rollout +(restart|undo)|autoscale|expose|run|exec|cp|debug)( |$)" \
  && deny_tool "Mutating kubectl commands are blocked: cluster changes go through GitOps (ArgoCD/Kargo). Read-only get/describe/logs are fine."
m "${SEP}helm +(install|upgrade|uninstall|delete|rollback)( |$)" \
  && deny_tool "helm install/upgrade/uninstall/rollback is blocked: releases go through GitOps. 'helm template' and 'helm lint' are fine."
m "${SEP}(argocd +app +(sync|delete|rollback|set|patch)|kargo +(promote|approve))( |$)" \
  && deny_tool "ArgoCD/Kargo promotions are a human decision."
m "${SEP}aws +[a-z0-9-]+ +(delete-|terminate-|remove-|deregister-|put-bucket-policy|put-role-policy|attach-role-policy|create-access-key|update-function-code)" \
  && deny_tool "Mutating AWS API calls are blocked from the agent. Use IaC + MR."
m "${SEP}az +[a-z0-9 -]+ +(delete|purge|create|update|set)( |$)" \
  && deny_tool "Mutating Azure CLI calls are blocked from the agent. Use IaC + MR."
m "${SEP}(docker|podman) +(push|login)( |$)|${SEP}(npm|pnpm|yarn) +publish( |$)|${SEP}(twine +upload|uv +publish|cargo +publish|mix +hex\.publish)( |$)" \
  && deny_tool "Publishing artifacts is a release step, not an agent step."

# --- Guardrail tampering
m "(\.pi/(settings\.json|extensions/|gates\.sh|harness/|agent/(settings|models|auth)\.json|agent/extensions/)|\.agents/gates\.sh|\.claude/(settings[^ ]*\.json|hooks/|gates\.sh)|AGENT_GATE=off|PI_TRUST_[A-Z]+=)" \
  && m "(>|tee |sed +-i|perl +-i|cp |mv |rm |chmod |ln |install |truncate |AGENT_GATE=off|PI_TRUST_[A-Z]+=)" \
  && deny_tool "The agent may not change its own guardrails (.pi settings/extensions/gates, harness core) via the shell. Propose the change to the user."

# --- Secrets exfiltration patterns
m "(cat|less|more|head|tail|bat|strings|base64|xxd|cp|scp)( +[^ ]+)* +[^ ]*(\.env([. ]|$)|id_(rsa|ed25519|ecdsa)|\.pem( |$)|\.p12|\.pfx|credentials( |$)|\.netrc|\.pgpass|kubeconfig|auth\.json)" \
  && ! m "\.env\.(example|sample|template|dist)" \
  && deny_tool "Reading secret material (.env, keys, credentials) is blocked. Use .env.example or ask the user for the specific non-secret value."
m "${SEP}(printenv|env|set|export +-p)( *$| *\|)" \
  && deny_tool "Dumping the whole environment would expose tokens. Print the specific non-secret variable you need."

# Host credentials stay on the host. Typed vcs_* tools are the only path that may use them.
m "${SEP}(security +find-generic-password|security +dump-keychain|az +account +get-access-token)( |$)" \
  && deny_tool "Reading the keychain or minting a cloud token from the shell is blocked. The host broker injects model keys; the agent never sees them."
m "${SEP}(ssh-add|ssh-keygen)( |$)" \
  && deny_tool "SSH agent and key operations are blocked from the agent."
m "${SEP}(scp|sftp)( |$)" \
  && deny_tool "scp/sftp are blocked. Use vcs_fetch, vcs_push, vcs_clone or mr_open for repository hosting."
m "/run/secrets|/run/pi-harness|litellm_key|provider_key" \
  && m "(cat|less|more|head|tail|cp |strings|base64|xxd|python|perl|ruby|node)" \
  && deny_tool "Reading harness secret files is blocked. Model keys stay in the host broker."
m "\.pi/gate-waiver" \
  && m "(>|tee |sed +-i|perl +-i|cp |mv |rm |chmod |ln |install )" \
  && deny_tool "The agent may not write .pi/gate-waiver. A waiver counts only after a person confirms it, and unattended profiles disable waivers."

exit 0
