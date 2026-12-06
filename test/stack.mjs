// Loads the full extension stack together (trust + vendored first-party examples + pinned community
// packages + Pi's built-in codemode) in a real Pi runtime with a fake model, and checks that they
// load without conflicts and that the trust guardrails also hold for tool calls made from codemode
// scripts. Run: node ~/.pi/harness/test/stack.mjs   (resolves Pi like e2e.mjs)
import { execSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url));
const BUNDLE = resolve(HERE, "..");
const SRC_AGENT = existsSync(join(BUNDLE, "agent", "extensions", "trust")) ? join(BUNDLE, "agent") : (process.env.PI_CODING_AGENT_DIR ?? join(homedir(), ".pi", "agent"));
const CORE_DIR = process.env.HARNESS_CORE_DIR ?? join(BUNDLE, "core");

function piDir() {
  const cands = [process.env.PI_PKG_DIR, join(process.cwd(), "node_modules"), execSync("npm root -g").toString().trim()].filter(Boolean);
  for (const c of cands) {
    const p = c.endsWith("pi-coding-agent") ? c : join(c, "@earendil-works", "pi-coding-agent");
    if (existsSync(join(p, "package.json"))) return p;
  }
  throw new Error("Pi not found. npm i -g @earendil-works/pi-coding-agent, or set PI_PKG_DIR");
}
const PI = piDir();
const NM = resolve(PI, "..", "..");
const entry = (dir) => pathToFileURL(join(dir, JSON.parse(readFileSync(join(dir, "package.json"), "utf8")).main ?? "dist/index.js")).href;
const AI = [join(PI, "node_modules", "@earendil-works", "pi-ai"), join(PI, "..", "pi-ai")].find((d) => existsSync(join(d, "package.json")));
const pi = await import(entry(PI));
const ai = await import(entry(AI));

// Community packages: installed by `pi install` under ~/.pi/agent/npm, or next to Pi (tests).
const settings = JSON.parse(readFileSync(join(SRC_AGENT, "settings.json"), "utf8"));
const community = (settings.packages ?? []).filter((p) => typeof p === "string" && p.startsWith("npm:")).map((p) => p.slice(4).replace(/@[^@/]+$/, ""));
const pkgDirs = [];
for (const name of community) {
  const d = [join(homedir(), ".pi", "agent", "npm", "node_modules", name), join(NM, name),
    ...(process.env.PI_PACKAGES_DIR ? [join(process.env.PI_PACKAGES_DIR, name)] : [])].find((x) => existsSync(join(x, "package.json")));
  if (d) pkgDirs.push(d);
  else console.log(`skip  ${name} not installed (pi install npm:${name})`);
}

const T = mkdtempSync(join(tmpdir(), "pi-stack-"));
const AGENT = join(T, "agent");
const REPO = join(T, "repo");
mkdirSync(join(AGENT, "agents"), { recursive: true });
mkdirSync(REPO);
execSync("git init -q -b main && git config user.email t@t && git config user.name t && git commit -q --allow-empty -m init && git checkout -qb feature/x", { cwd: REPO });
writeFileSync(join(REPO, ".env"), "TOKEN=supersecret\n");
process.env.HARNESS_CORE_DIR = CORE_DIR;
process.env.PI_CODING_AGENT_DIR = AGENT;
process.env.PI_TRUST_SANDBOX = "auto";
process.env.AGENT_GATE = "off";

const extDir = join(SRC_AGENT, "extensions");
const ownExtensions = readdirSync(extDir).map((f) => join(extDir, f)).filter((p) => p.endsWith(".ts") || existsSync(join(p, "index.ts")));

const faux = ai.createFauxCore({ api: "faux-test", provider: "faux", models: [{ id: "faux-1" }] });
const modelRuntime = await pi.ModelRuntime.create({ modelsPath: null, refreshOnCreate: false, allowModelNetwork: false });
modelRuntime.registerProvider("faux", {
  name: "faux", baseUrl: "http://localhost", apiKey: "x", api: "faux-test", streamSimple: faux.streamSimple,
  models: [{ id: "faux-1", name: "faux", reasoning: false, input: ["text"], contextWindow: 200000, maxTokens: 8000, cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 } }],
});
const loader = new pi.DefaultResourceLoader({
  cwd: REPO, agentDir: AGENT, noExtensions: true,
  additionalExtensionPaths: [...ownExtensions, ...pkgDirs],
  extensionFactories: [pi.createCodemodeExtension({ mode: "on" })],
});
await loader.reload();
const settingsManager = pi.SettingsManager.create(REPO, AGENT);
settingsManager.applyOverrides({ defaultTools: settings.defaultTools ?? [] });
const { session } = await pi.createAgentSession({
  cwd: REPO, agentDir: AGENT, model: modelRuntime.getModel("faux", "faux-1"), modelRuntime,
  resourceLoader: loader, settingsManager, sessionManager: pi.SessionManager.inMemory(),
});
await session.bindExtensions?.({});

let pass = 0, fail = 0;
const check = (ok, label, detail = "") => {
  if (ok) { pass++; console.log(`ok    ${label}`); } else { fail++; console.log(`FAIL  ${label}${detail ? `\n      ${String(detail).slice(0, 500)}` : ""}`); }
};
const textOf = (m) => (typeof m.content === "string" ? m.content : (m.content ?? []).map((c) => c.text ?? "").join(""));

const { errors, warnings = [] } = loader.getExtensions();
check(errors.length === 0, `all ${ownExtensions.length + pkgDirs.length} extensions load without errors`, JSON.stringify(errors));
for (const w of warnings) console.log(`warn  ${w.path}: ${w.warning}`);

const active = session.getActiveToolNames();
for (const t of ["read", "bash", "edit", "write", "grep", "find", "ls", "codemode", "delegate", "todo", "questionnaire"]) {
  check(active.includes(t), `tool active: ${t}`, active.join(","));
}
if (pkgDirs.some((d) => d.includes("pi-lsp"))) check(session.getAllTools().some((t) => t.name.startsWith("lsp")), "pi-lsp registers its lsp tools", session.getAllTools().map((t) => t.name).join(","));

async function turn(responses) {
  const before = session.messages.length;
  faux.setResponses(responses);
  await session.prompt("go");
  return session.messages.slice(before).filter((m) => m.role === "toolResult");
}
const call = (name, input) => ai.fauxAssistantMessage(ai.fauxToolCall(name, input), { stopReason: "toolUse" });

let r = await turn([call("codemode", { code: 'const r = await tools.bash({ command: "git push --force origin feature/x" }).then(() => "ran", (e) => "blocked: " + e.message);\nreturn r;' }), ai.fauxAssistantMessage("ok")]);
check(r[0] && /blocked: .*Force-push/s.test(textOf(r[0])), "guard also blocks a force-push issued from a codemode script", r[0] && textOf(r[0]));

r = await turn([call("grep", { pattern: "TOKEN", path: ".env" }), ai.fauxAssistantMessage("ok")]);
check(r[0]?.isError && /secrets/.test(textOf(r[0])), "grep on .env blocked", r[0] && textOf(r[0]));

// Skills: global (agent/skills) and workspace (.pi/skills) load cleanly, names are unique, and the
// workspace skills do not shadow a global one (the same name in two places is ambiguous for /skill:).
const WS_SKILLS = join(BUNDLE, "workspace-template", ".pi", "skills");
const globalSkills = pi.loadSkillsFromDir({ dir: join(SRC_AGENT, "skills"), source: "user" });
const wsSkills = existsSync(WS_SKILLS) ? pi.loadSkillsFromDir({ dir: WS_SKILLS, source: "project" }) : { skills: [], diagnostics: [] };
const diags = [...globalSkills.diagnostics, ...wsSkills.diagnostics];
check(diags.length === 0, `all ${globalSkills.skills.length + wsSkills.skills.length} skills load without diagnostics`, JSON.stringify(diags));
const names = [...globalSkills.skills, ...wsSkills.skills].map((x) => x.name);
check(new Set(names).size === names.length, "skill names are unique across global and workspace", names.join(","));
check(names.every((n) => n.length <= 64 && /^[a-z0-9-]+$/.test(n)) && [...globalSkills.skills, ...wsSkills.skills].every((x) => x.description.length > 20 && x.description.length <= 1024), "skill names and descriptions follow the Agent Skills limits");

session.dispose();
rmSync(T, { recursive: true, force: true });
console.log(`\nstack: ${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
