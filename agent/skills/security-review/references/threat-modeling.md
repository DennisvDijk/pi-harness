# Threat modelling (lightweight)

1. **Draw the flow** in words or Mermaid: actors, processes, data stores, external systems, and
   the trust boundaries between them.
2. **Per element crossing a boundary, ask the STRIDE questions:**
   - Spoofing: can someone pretend to be this actor or service?
   - Tampering: can data in transit or at rest be changed undetected?
   - Repudiation: can an action be denied for lack of audit trail?
   - Information disclosure: what leaks, to whom, through which channel (logs, errors, prompts)?
   - Denial of service: what is cheap to send and expensive to process?
   - Elevation of privilege: which path turns lower rights into higher ones?
3. **For agentic systems add:** untrusted content reaching the model, tools that act on the
   world, credentials the agent holds, and what a fully compromised agent could reach (blast radius).
4. **Rank** by likelihood × impact; record mitigations that exist and gaps that remain.
5. **Output:** a table `threat | element | mitigation in place | gap | severity`.
