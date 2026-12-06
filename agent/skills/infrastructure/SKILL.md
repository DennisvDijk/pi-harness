---
name: infrastructure
description: Inspect, troubleshoot and propose changes to infrastructure (Kubernetes, Terraform/OpenTofu, Helm, ArgoCD/Kargo, cloud) through GitOps only. Use for infra questions, incidents, drift analysis, or when a change to infrastructure is needed.
---
# Infrastructure

Inspection is read-only; change happens only through a merge request to the GitOps repo. The
trust guard blocks mutating kubectl/helm/terraform/argocd/cloud commands regardless.

## Inspect
- Kubernetes: `kubectl get/describe/logs/events`, `kubectl diff -f` against the rendered manifests.
- Terraform/OpenTofu: `plan` (never `apply`), `state list/show`, `validate`.
- Helm: `helm template` + `kubeconform`, `helm get values` for what is deployed.
- ArgoCD/Kargo: `argocd app get/diff/history`; promotions are a human step.
- Wrap repeated inspections as scripts in `tools/infrastructure/` (workspace) so the output is
  compact and reproducible.

## Troubleshoot
1. Symptom, impact and since when. 2. What changed (deploys, config, dependencies, certificates,
quotas). 3. Hypotheses ranked by likelihood, each with the check that confirms or kills it.
4. Run the checks, one at a time, recording results. 5. Root cause with evidence, then mitigation
and the permanent fix as separate items.

## Change
1. Write the change as code in the GitOps repo on a feature branch.
2. Show the diff that will be applied (`terraform plan`, `helm template | diff`, `kubectl diff`).
3. Fill `templates/change-proposal.md`: risk, blast radius, rollback, verification after rollout.
4. Hand over the MR. Applying, syncing and promoting are human or pipeline steps.

Never print secrets (kubectl get secret -o yaml, env dumps). Treat production as read-only, always.
