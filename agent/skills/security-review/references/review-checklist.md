# Review checklist

- **AuthN/AuthZ:** missing or bypassable checks, IDOR, trust in client-supplied identity or roles,
  authorization done in the UI only.
- **Injection:** SQL, shell/command (string-built subprocess calls), template, LDAP, path
  traversal, SSRF (user-controlled URLs, including tool/agent fetches), unsafe deserialization, XXE.
- **Secrets:** hardcoded credentials, secrets in logs, errors, URLs or prompts; over-broad tokens;
  long-lived keys where workload identity (IRSA, Entra workload identity) is possible.
- **Data protection:** personal data (incl. Dutch identifiers such as BSN, IBAN) in logs, traces or
  LLM prompts; retention; EU data residency of every processor, including model providers.
- **Supply chain:** new or upgraded dependencies (pinned? maintained? typosquat? licence?),
  unpinned base images or CI actions, `curl | sh` in build steps, install scripts, unsigned images.
- **IaC/Kubernetes:** public exposure, wildcard IAM, missing encryption, privileged pods, missing
  securityContext/readOnlyRootFilesystem, service accounts scoped too broadly, NetworkPolicy gaps.
- **LLM/agent code:** prompt-injection paths from untrusted content into tool calls, tools that
  can exfiltrate data, missing output validation, model output used as code, SQL or shell.
- **Crypto and transport:** home-grown crypto, weak algorithms, disabled TLS verification.
- **Operability as security:** missing audit logging for privileged actions, no rate limiting on
  expensive endpoints, error messages that leak internals.
