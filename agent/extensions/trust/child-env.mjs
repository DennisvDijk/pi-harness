/**
 * Environment for a delegate child. Default-deny: only a named allow-list is copied,
 * and anything that looks like a credential is dropped even if it matched.
 * Model auth for the child must come from the profile's models.json (`!` keychain
 * command or the in-container inject gateway), not from inherited secrets.
 */
const PASS = new Set([
  "PATH", "HOME", "USER", "LOGNAME", "SHELL", "LANG", "TERM", "TMPDIR", "TMP", "TZ",
  "PI_PROFILE", "PI_PROFILE_FILE", "PI_CODING_AGENT_DIR", "PI_CODING_AGENT_SESSION_DIR",
  "PI_SANDBOX_FILE", "PI_SANDBOX", "PI_TRUST_SANDBOX", "PI_TRUST_EXTENSION",
  "HARNESS_CORE_DIR", "HARNESS_SHARE", "NODE_USE_SYSTEM_CA", "NODE_EXTRA_CA_CERTS",
  "SSL_CERT_FILE", "SSL_CERT_DIR", "REQUESTS_CA_BUNDLE", "CURL_CA_BUNDLE", "GIT_SSL_CAINFO",
  "NPM_CONFIG_CAFILE", "PIP_CERT", "HTTP_PROXY", "HTTPS_PROXY", "NO_PROXY",
  "http_proxy", "https_proxy", "no_proxy", "ALL_PROXY", "all_proxy",
  "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME", "XDG_DATA_HOME",
  "LC_ALL", "LC_CTYPE", "CI",
]);

const CRED = /(API_KEY|TOKEN|SECRET|PASSWORD|CREDENTIAL|AUTH_SOCK|_KEY)$/i;

export function childEnv(parent, role, depth) {
  const out = {};
  for (const [k, v] of Object.entries(parent ?? {})) {
    if (typeof v !== "string") continue;
    if (PASS.has(k) || k.startsWith("LC_") || k.startsWith("PI_HARNESS_")) out[k] = v;
  }
  for (const k of Object.keys(out)) {
    if (CRED.test(k)) delete out[k];
  }
  delete out.SSH_AUTH_SOCK;
  delete out.PI_ATTEST_KEY;
  delete out.PI_GATE_WAIVER_APPROVED;
  delete out.PI_TRUST_ALLOW_PUSH;
  out.PI_TRUST_ROLE = role;
  out.PI_TRUST_DEPTH = String(depth);
  out.AGENT_GATE = "off";
  out.PI_GATE_WAIVER = "off";
  return out;
}
