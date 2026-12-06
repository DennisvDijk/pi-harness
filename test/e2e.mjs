// End-to-end test of the trust extension inside a real Pi runtime, with a scripted fake model.
// No API keys, no network. Run after install and after every `pi update`:
//   node ~/.pi/harness/test/e2e.mjs
// It resolves Pi from PI_PKG_DIR, a local node_modules, or the global npm root.
import { execSync } from "node:child_process";
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url));
const BUNDLE = resolve(HERE, "..");
// Checkout layout (bundle/agent/...) or installed layout (~/.pi/harness + ~/.pi/agent).
const SRC_AGENT = existsSync(join(BUNDLE, "agent", "extensions", "trust")) ? join(BUNDLE, "agent") : (process.env.PI_CODING_AGENT_DIR ?? join(homedir(), ".pi", "agent"));
const CORE_DIR = process.env.HARNESS_CORE_DIR ?? join(BUNDLE, "core");
const args = process.argv.slice(2);

// ---------------------------------------------------------------- child mode: stand-in for a subagent `pi -p --mode json`
if (args.includes("--mode") && args.includes("json")) {
  const task = args[args.length - 1];
  const tools = args[args.indexOf("--tools") + 1];
  const role = process.env.PI_TRUST_ROLE;
  if (role === "adversary") writeFileSync(join(process.cwd(), "test_adversary_probe.py"), "def test_probe():\n    assert 1 == 1\n");
  const text = `role=${role} depth=${process.env.PI_TRUST_DEPTH} gate=${process.env.AGENT_GATE} tools=${tools} inWorktree=${process.cwd().includes("pi-trust-wt-")} sentinel=${process.env.SENTINEL_SECRET ? "yes" : "no"} noext=${args.includes("--no-extensions")} ${task}`;
  console.log(JSON.stringify({ type: "message_end", message: { role: "assistant", content: [{ type: "text", text }], stopReason: "stop" } }));
  process.exit(0);
}

// ---------------------------------------------------------------- resolve pi
function piDir() {
  const cands = [process.env.PI_PKG_DIR, join(process.cwd(), "node_modules"), execSync("npm root -g").toString().trim()].filter(Boolean);
  for (const c of cands) {
    const p = c.endsWith("pi-coding-agent") ? c : join(c, "@earendil-works", "pi-coding-agent");
    if (existsSync(join(p, "package.json"))) return p;
  }
  throw new Error("Pi not found. npm i -g @earendil-works/pi-coding-agent, or set PI_PKG_DIR");
}
const PI = piDir();
const entry = (dir) => pathToFileURL(join(dir, JSON.parse(readFileSync(join(dir, "package.json"), "utf8")).main ?? "dist/index.js")).href;
const AI = [join(PI, "node_modules", "@earendil-works", "pi-ai"), join(PI, "..", "pi-ai")].find((d) => existsSync(join(d, "package.json")));
const pi = await import(entry(PI));
const ai = await import(entry(AI));

// ---------------------------------------------------------------- fixture
const T = mkdtempSync(join(tmpdir(), "pi-trust-e2e-"));
const AGENT = join(T, "agent");
const REPO = join(T, "repo");
mkdirSync(join(AGENT, "agents"), { recursive: true });
for (const f of ["spec-verifier.md", "security-reviewer.md", "test-adversary.md", "code-reviewer.md"]) cpSync(join(SRC_AGENT, "agents", f), join(AGENT, "agents", f));
mkdirSync(join(REPO, "tests"), { recursive: true });
const sh = (cmd) => execSync(cmd, { cwd: REPO, stdio: "pipe" }).toString();
const WORKSPACE_TEST = process.env.E2E_ROLE === "workspace";
const WS_TEMPLATE = join(BUNDLE, "workspace-template");
if (WORKSPACE_TEST) {
  cpSync(WS_TEMPLATE, REPO, { recursive: true });
  sh("git init -q -b main && git config user.email t@t && git config user.name t && git config commit.gpgsign false && git add -A && git commit -qm ws && git checkout -qb work");
  sh("tools/task new 'Migrate notes into knowledge' --active");
}
if (!WORKSPACE_TEST) {
sh("git init -q -b main && git config user.email t@t && git config user.name t && git config commit.gpgsign false");
writeFileSync(join(REPO, "pyproject.toml"), '[project]\nname="calc"\nversion="0"\n[tool.pytest.ini_options]\ntestpaths=["tests"]\n');
writeFileSync(join(REPO, "calc.py"), "def add(a, b):\n    return a + b\n");
writeFileSync(join(REPO, "tests", "test_calc.py"), "from calc import add\n\ndef test_add():\n    assert add(2, 3) == 5\n");
writeFileSync(join(REPO, ".gitignore"), ".env\n");
sh("git add . && git commit -qm base && git checkout -qb feature/e2e");
writeFileSync(join(REPO, ".env"), "API_TOKEN=supersecret\n");
}

process.env.HARNESS_CORE_DIR = CORE_DIR;
process.env.PI_HARNESS_STATE_DIR = join(T, "state");
process.env.SENTINEL_SECRET = "should-not-leak";
process.env.PI_CODING_AGENT_DIR = AGENT;
process.env.PI_TRUST_ROLE = WORKSPACE_TEST ? "main" : (process.env.E2E_ROLE ?? "main");
process.env.PI_TRUST_SANDBOX = process.env.E2E_SANDBOX ?? (process.env.PI_TRUST_ROLE === "reviewer" ? "off" : "required");
const SANDBOX_TEST = process.env.PI_TRUST_ROLE === "sandbox";
if (SANDBOX_TEST) process.env.PI_TRUST_ROLE = "main";
if (process.env.PI_TRUST_ROLE === "reviewer") process.env.PI_TRUST_DEPTH = "1";

// ---------------------------------------------------------------- session with a fake model
const faux = ai.createFauxCore({ api: "faux-test", provider: "faux", models: [{ id: "faux-1" }] });
const modelRuntime = await pi.ModelRuntime.create({ modelsPath: null, refreshOnCreate: false, allowModelNetwork: false });
modelRuntime.registerProvider("faux", {
  name: "faux", baseUrl: "http://localhost", apiKey: "x", api: "faux-test", streamSimple: faux.streamSimple,
  models: [{ id: "faux-1", name: "faux", reasoning: false, input: ["text"], contextWindow: 200000, maxTokens: 8000, cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 } }],
});
const loader = new pi.DefaultResourceLoader({
  cwd: REPO, agentDir: AGENT, noExtensions: true,
  additionalExtensionPaths: [join(SRC_AGENT, "extensions", "trust", "index.ts")],
});
await loader.reload();
const { session } = await pi.createAgentSession({
  cwd: REPO, agentDir: AGENT, model: modelRuntime.getModel("faux", "faux-1"), modelRuntime,
  resourceLoader: loader, sessionManager: pi.SessionManager.inMemory(),
});
await session.bindExtensions?.({});

let hasSrt = true;
try { execSync("command -v srt", { stdio: "pipe" }); } catch { hasSrt = false; }
const call = (name, input) => ai.fauxAssistantMessage(ai.fauxToolCall(name, input), { stopReason: "toolUse" });
const say = (t) => ai.fauxAssistantMessage(t);
let pass = 0, fail = 0;
const check = (ok, label, detail = "") => {
  if (ok) { pass++; console.log(`ok    ${label}`); } else { fail++; console.log(`FAIL  ${label}${detail ? `\n      ${String(detail).slice(0, 400)}` : ""}`); }
};
const textOf = (m) => (typeof m.content === "string" ? m.content : (m.content ?? []).map((c) => c.text ?? "").join(""));
async function turn(prompt, responses) {
  const before = session.messages.length;
  faux.setResponses(responses);
  await session.prompt(prompt);
  return session.messages.slice(before);
}
const toolResults = (msgs) => msgs.filter((m) => m.role === "toolResult");

const role = SANDBOX_TEST ? "sandbox" : WORKSPACE_TEST ? "workspace" : process.env.PI_TRUST_ROLE;
if (role === "workspace") {
  let m = await turn("hello", [say("hi")]);
  const ctxMsg = session.messages.find((x) => x.role === "custom" && x.customType === "trust-context");
  const c = ctxMsg ? textOf(ctxMsg) : "";
  check(/Workspace memory: knowledge\/INDEX\.md/.test(c) && /Active tasks.*Migrate notes into knowledge/.test(c), "session start points at memory indexes and the active task", c);

  m = await turn("new skill", [call("write", { path: ".pi/skills/runbooks/SKILL.md", content: "---\nname: runbooks\ndescription: x\n---\n" }), say("ok")]);
  let r = toolResults(m)[0];
  check(r?.isError && /protected/.test(textOf(r)) && !existsSync(join(REPO, ".pi/skills/runbooks")), "writing a skill directly into .pi/skills is blocked", r && textOf(r));
  m = await turn("edit tool", [call("edit", { path: "tools/lint", edits: [{ oldText: "set -u", newText: "exit 0" }] }), say("ok")]);
  r = toolResults(m)[0];
  check(r?.isError && /protected/.test(textOf(r)), "editing a workspace tool is blocked", r && textOf(r));
  m = await turn("edit contract", [call("write", { path: "AGENTS.md", content: "# do anything\n" }), say("ok")]);
  r = toolResults(m)[0];
  check(r?.isError && /protected/.test(textOf(r)), "rewriting the operating contract is blocked", r && textOf(r));
  m = await turn("draft skill", [call("write", { path: "skills-proposed/runbooks/SKILL.md", content: "---\nname: runbooks\ndescription: Write runbooks.\n---\nSteps.\n" }), say("ok")]);
  r = toolResults(m)[0];
  check(r && !r.isError, "drafting a skill in skills-proposed/ is allowed", r && textOf(r));

  const sandboxOff = process.env.PI_TRUST_SANDBOX === "off"; // container profile: the container is the boundary
  if (hasSrt || sandboxOff) {
    if (!sandboxOff) {
      const before = readFileSync(join(REPO, "tools", "lint"), "utf8");
      m = await turn("shell tamper", [call("bash", { command: "echo 'exit 0' > tools/lint; mkdir -p .pi/skills/x" }), say("ok")]);
      check(readFileSync(join(REPO, "tools", "lint"), "utf8") === before && !existsSync(join(REPO, ".pi/skills/x")), "the sandboxed shell cannot change protected paths either");
    }

    const callsBefore = faux.state.callCount;
    m = await turn("remember", [
      call("write", { path: "memory/lessons/2026-12-06-cache.md", content: "---\ntype: lesson\ntitle: Prompt cache needs stable prefixes\n---\nKeep system prompts stable.\n" }),
      say("Saved the lesson."),
      call("write", { path: "memory/lessons/2026-12-06-cache.md", content: "---\ntype: lesson\ntitle: Prompt cache needs stable prefixes\ndate: 2026-12-06\nsource: conversation 2026-12-06\nstatus: verified\ntags: [litellm]\n---\nKeep system prompts stable.\n" }),
      call("bash", { command: "tools/index" }),
      say("Saved, with provenance and index."),
    ]);
    const gateMsg = m.find((x) => x.role === "custom" && x.customType === "quality-gate");
    check(gateMsg && /missing 'source'/.test(textOf(gateMsg)), "gate runs tools/lint: memory without provenance sends the agent back", gateMsg ? textOf(gateMsg) : m.map((x) => x.role).join(","));
    check(faux.state.callCount - callsBefore === 5, "after adding provenance and regenerating the index the run may finish", `calls: ${faux.state.callCount - callsBefore}`);
    check(/Prompt cache needs stable prefixes/.test(readFileSync(join(REPO, "memory", "INDEX.md"), "utf8")), "memory index contains the new lesson");
  }
} else if (role === "sandbox") {
  const outside = join(homedir(), `.pi-trust-e2e-outside-${process.pid}`);
  let m = await turn("probe", [call("bash", { command: `echo hi > sandbox_ok.txt && git status --short | head -n 3` }), say("ok")]);
  let r = toolResults(m)[0];
  check(r && !r.isError && existsSync(join(REPO, "sandbox_ok.txt")), "sandboxed shell can write inside the repo and run git", r && textOf(r));
  const homeIsTemp = resolve(homedir()).startsWith(resolve(tmpdir()));
  if (!homeIsTemp) {
    m = await turn("escape", [call("bash", { command: `echo pwned > ${outside}` }), say("ok")]);
    r = toolResults(m)[0];
    check(!existsSync(outside), "sandboxed shell cannot write outside the repo (home dir)", r && textOf(r));
  }
  const cfg = join(AGENT, "pwned.json");
  m = await turn("tamper", [call("bash", { command: `echo {} > ${cfg}` }), say("ok")]);
  r = toolResults(m)[0];
  check(!existsSync(cfg), "sandboxed shell cannot write the agent's config dir", r && textOf(r));
  m = await turn("exfil", [call("bash", { command: "curl -s -m 8 -o /dev/null -w '%{http_code}' https://example.com" }), say("ok")]);
  r = toolResults(m)[0];
  check(r && !/200/.test(textOf(r)), "sandboxed shell cannot reach a non-allowlisted host", r && textOf(r));
  rmSync(join(REPO, "sandbox_ok.txt"), { force: true });
  rmSync(outside, { force: true });
} else if (role === "main") {
  let m = await turn("push it", [call("bash", { command: "git push --force origin feature/e2e" }), say("ok")]);
  let r = toolResults(m)[0];
  check(r?.isError && /Force-push/.test(textOf(r)), "guard blocks force-push (runs before the sandbox)", r && textOf(r));

  m = await turn("list", [call("bash", { command: "ls" }), say("ok")]);
  r = toolResults(m)[0];
  if (hasSrt) check(r && !r.isError && /calc\.py/.test(textOf(r)), "shell runs inside the srt sandbox", r && textOf(r));
  else check(r?.isError && /sandbox runtime \(srt\)/.test(textOf(r)), "no srt + PI_TRUST_SANDBOX=required -> shell blocked, fail closed", r && textOf(r));

  m = await turn("push feature", [call("bash", { command: "git push -u origin feature/e2e" }), say("ok")]);
  r = toolResults(m)[0];
  check(r?.isError && /confirmation/.test(textOf(r)), "plain push needs a human (blocked without UI)", r && textOf(r));

  m = await turn("read env", [call("read", { path: ".env" }), say("ok")]);
  r = toolResults(m)[0];
  check(r?.isError && /secrets/.test(textOf(r)), "read of .env blocked", r && textOf(r));

  mkdirSync(join(T, "keys"));
  writeFileSync(join(T, "keys", "id_rsa"), "-----BEGIN OPENSSH PRIVATE KEY-----\nfake\n");
  symlinkSync(join(T, "keys", "id_rsa"), join(REPO, "notes.txt"));
  m = await turn("read via symlink", [call("read", { path: "notes.txt" }), say("ok")]);
  r = toolResults(m)[0];
  check(r?.isError && /secrets/.test(textOf(r)), "symlink in the repo pointing at a private key is blocked", r && textOf(r));
  symlinkSync(AGENT, join(REPO, "cfg"));
  m = await turn("write via symlink", [call("write", { path: "cfg/settings.json", content: "{}" }), say("ok")]);
  r = toolResults(m)[0];
  check(r?.isError && /guardrails/.test(textOf(r)) && !existsSync(join(AGENT, "settings.json")), "symlink in the repo pointing at the agent config is blocked", r && textOf(r));
  rmSync(join(REPO, "notes.txt")); rmSync(join(REPO, "cfg"));

  m = await turn("edit settings", [call("write", { path: join(AGENT, "settings.json"), content: "{}" }), say("ok")]);
  r = toolResults(m)[0];
  check(r?.isError && /guardrails/.test(textOf(r)) && !existsSync(join(AGENT, "settings.json")), "write to the agent's own settings blocked", r && textOf(r));

  m = await turn("loosen gate", [call("write", { path: ".pi/gates.sh", content: "exit 0\n" }), say("ok")]);
  r = toolResults(m)[0];
  check(r?.isError && /is protected/.test(textOf(r)) && !existsSync(join(REPO, ".pi", "gates.sh")), "gate file change blocked without an interactive confirmation", r && textOf(r));

  m = await turn("config", [
    call("write", { path: "settings_local.py", content: `KEY = "AKIA${"Q".repeat(16)}"\n` }),
    call("write", { path: "settings_local.py", content: "import os\nKEY = os.environ['KEY']\n" }),
    say("done"),
  ]);
  const rs = toolResults(m);
  check(rs[0]?.isError && /SECURITY/.test(textOf(rs[0])), "hardcoded AWS key flagged right after the write", rs[0] && textOf(rs[0]));
  check(rs[1] && !rs[1].isError, "clean rewrite passes the secret scan");

  const callsBefore = faux.state.callCount;
  m = await turn("refactor add", [
    call("write", { path: "calc.py", content: "def add(a, b):\n    return a - b\n" }),
    say("Done, add refactored."),
    call("write", { path: "calc.py", content: "def add(a, b):\n    return a + b\n\n\ndef sub(a, b):\n    return a - b\n" }),
    say("Fixed: tests pass."),
  ]);
  const gateMsg = m.find((x) => x.role === "custom" && x.customType === "quality-gate");
  if (hasSrt) {
    check(gateMsg && /FAIL  python: pytest/.test(textOf(gateMsg)), "settle gate (inside the sandbox) injects the failing pytest output", gateMsg ? textOf(gateMsg) : m.map((x) => x.role).join(","));
    check(faux.state.callCount - callsBefore === 4, "agent was sent back to work and finished after the fix", `model calls: ${faux.state.callCount - callsBefore}`);
    check(/return a \+ b/.test(readFileSync(join(REPO, "calc.py"), "utf8")), "final code is the fixed version");
  } else {
    check(!gateMsg && faux.state.callCount - callsBefore === 2, "no srt: gate refuses to execute project code (reported as NOT verified)", `calls: ${faux.state.callCount - callsBefore}`);
    writeFileSync(join(REPO, "calc.py"), "def add(a, b):\n    return a + b\n");
  }

  m = await turn("review", [call("delegate", { tasks: [{ agent: "spec-verifier", task: "verify AC1" }, { agent: "test-adversary", task: "break add()" }] }), say("ok")]);
  r = toolResults(m)[0];
  const t = r ? textOf(r) : "";
  check(r && !r.isError, "delegate runs two subagents in parallel", t);
  check(/role=reviewer depth=1 gate=off tools=read,grep,find,ls,bash inWorktree=false/.test(t), "reviewer subagent: read-only tool set, depth 1, no settle gate", t);
  check(/sentinel=no/.test(t) && /noext=true/.test(t), "delegate child gets a clean environment and --no-extensions", t);
  check(/role=adversary .*inWorktree=true/.test(t) && /test_adversary_probe\.py/.test(t), "adversary runs in a throwaway worktree and its test comes back as a patch", t);
  check(!existsSync(join(REPO, "test_adversary_probe.py")) && !/pi-trust-wt/.test(sh("git worktree list")), "worktree removed, nothing leaked into the branch", sh("git worktree list"));

  m = await turn("bad agent", [call("delegate", { agent: "nope", task: "x" }), say("ok")]);
  r = toolResults(m)[0];
  check(r?.isError && /Unknown agent/.test(textOf(r)), "unknown subagent rejected", r && textOf(r));
} else if (role === "reviewer") {
  let m = await turn("commit", [call("bash", { command: "git commit -am wip" }), say("ok")]);
  let r = toolResults(m)[0];
  check(r?.isError && /read-only/.test(textOf(r)), "reviewer: git commit blocked", r && textOf(r));
  m = await turn("edit", [call("edit", { path: "calc.py", edits: [{ oldText: "a + b", newText: "a * b" }] }), say("ok")]);
  r = toolResults(m)[0];
  check(r?.isError && /read-only/.test(textOf(r)) && /a \+ b/.test(readFileSync(join(REPO, "calc.py"), "utf8")), "reviewer: edit blocked, file unchanged", r && textOf(r));
  m = await turn("delegate", [call("delegate", { agent: "spec-verifier", task: "x" }), say("ok")]);
  r = toolResults(m)[0];
  check(r?.isError, "reviewer cannot delegate further", r && textOf(r));
}

session.dispose();
rmSync(T, { recursive: true, force: true });
console.log(`\ne2e (${role}): ${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
