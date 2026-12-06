# Infrastructure tools

Read-only wrappers around infrastructure CLIs (for example `kubectl get`, `terraform plan`,
`argocd app diff`) that return compact, structured output. Changes to infrastructure go
through GitOps merge requests; the trust guard blocks mutating commands regardless.
Keep credentials out of these scripts: rely on the CLI's own auth (SSO, IRSA, kube contexts).
