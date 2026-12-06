/**
 * Append-only audit JSONL outside the repo, plus an optional OTLP/JSON span.
 * No extra dependencies. The agent cannot write this file when state_dir is outside
 * the sandbox allow-list.
 *
 *   node audit.mjs append <file> '<json>'
 *   node audit.mjs otlp '<json>'     # print the OTLP payload, do not send
 */
import { appendFileSync, mkdirSync } from "node:fs";
import { dirname } from "node:path";
import { randomBytes } from "node:crypto";

export function appendAudit(file, event) {
  mkdirSync(dirname(file), { recursive: true });
  const row = { ts: new Date().toISOString(), ...event };
  appendFileSync(file, JSON.stringify(row) + "\n", { mode: 0o600 });
  const endpoint = process.env.OTEL_EXPORTER_OTLP_ENDPOINT;
  if (endpoint && process.env.PI_HARNESS_OTLP !== "0") {
    const payload = buildOtlp(row);
    fetch(endpoint.replace(/\/$/, "") + "/v1/traces", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(payload),
    }).catch(() => {});
  }
  return row;
}

export function buildOtlp(event) {
  const now = BigInt(Date.now()) * 1000000n;
  const traceId = randomBytes(16).toString("hex");
  const spanId = randomBytes(8).toString("hex");
  const attrs = Object.entries(event)
    .filter(([k, v]) => k !== "ts" && (typeof v === "string" || typeof v === "number" || typeof v === "boolean"))
    .slice(0, 16)
    .map(([key, value]) => ({
      key,
      value: typeof value === "string" ? { stringValue: value.slice(0, 200) } : { stringValue: String(value) },
    }));
  return {
    resourceSpans: [
      {
        resource: { attributes: [{ key: "service.name", value: { stringValue: "pi-harness" } }] },
        scopeSpans: [
          {
            scope: { name: "pi-harness" },
            spans: [
              {
                traceId,
                spanId,
                name: String(event.event || "pi-harness"),
                kind: 1,
                startTimeUnixNano: now.toString(),
                endTimeUnixNano: now.toString(),
                attributes: attrs,
              },
            ],
          },
        ],
      },
    ],
  };
}

if (import.meta.url === new URL(`file://${process.argv[1]}`).href || process.argv[1]?.endsWith("audit.mjs")) {
  const [cmd, a, b] = process.argv.slice(2);
  if (cmd === "append") {
    appendAudit(a, JSON.parse(b));
  } else if (cmd === "otlp") {
    process.stdout.write(JSON.stringify(buildOtlp(JSON.parse(a))));
  } else if (cmd) {
    process.stderr.write("usage: audit.mjs append <file> <json> | otlp <json>\n");
    process.exit(2);
  }
}
