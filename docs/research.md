# Pi trust harness: onderzoek, claim-check, gap-analyse en verbeterplan

Opgesteld: zondag 6 december 2026 (Europe/Amsterdam). Voor: Dennis. Taal: Nederlands (code en config-namen Engels).
Status: **alleen onderzoek**. Er is geen repo aangemaakt, niemand benaderd, en de bundel is niet uitgevoerd of gewijzigd.

---

## 0. Samenvatting in 12 punten

1. **De architectuur van de bundel klopt met de huidige consensus.** Deterministische afdwinging (hooks/gates) boven prompts, skills met progressive disclosure, korte AGENTS.md, onafhankelijke read-only reviewers, de hele agent in een sandbox, en herhaalbare gates in CI. Dit komt overeen met Anthropic (Claude Code best practices, harness-design Mar 2026), OpenAI (harness engineering, feb 2026) en Pi's eigen security-docs. Zie §2 en §3.
2. **De Harness Leaderboard-claim in de README is verouderd en nu onjuist.** Pi is niet "gedeeld #1" en niet "11× goedkoper dan OpenCode". Live-data van vandaag (v0.1.16): Pi (v1.2.0) zit in rangbracket 7, niet gelijk aan de kop; OpenCode is per opgeloste taak goedkoper ($0,76 tegen $0,79). Daarnaast meet het bord alleen open modellen, en Pi 1.2.0 is niet de versie die jij draait (1.7/1.8). Kies Pi om **controleerbaarheid** (extensie-API, kleine kern), niet om de ranglijst. Zie §2.1.
3. **Pi 1.8.0 is uit (3 dec 2026); de bundel is getest op 1.7.0.** Pi levert wekelijks een minor-release. De event-API die jij gebruikt (`agent_before_settle`, `tool_call`, `context`, `session_before_compact`) bestaat en is gedocumenteerd. Pin, bump per batch, draai `selftest.sh`. Zie §3.
4. **Grootste echte gaten in de bundel zelf (uit mijn code-review, niet uitgevoerd):**
   (a) de agent kan de gate omzeilen via `.pi/gate-waiver` en via schrijfbare gate-state in `.git/agent-harness/`;
   (b) in het container-profiel is de LiteLLM-key een bestand dat de agent zelf kan lezen;
   (c) de egress-allowlist is domeingebaseerd en breed (github.com, .githubusercontent.com, pypi, npm), dus een bruikbaar exfiltratiekanaal en alleen te verfijnen met L7-regels (OpenShell) of een twee-fasen-netwerk;
   (d) `git push`, `gh`, `glab` draaien **buiten** de sandbox met jouw tokens, beschermd door ~15 regex-regels. Anthropic raadt voor dit soort acties **getypeerde tools** aan; dat verwijdert de hele klasse "optie-injectie". Zie §6 en §8.
5. **Sandboxkeuze is per machine verschillend**, niet één antwoord. Aanbeveling: één `PI_SANDBOX=`-schakelaar met backends `srt` (Mac zonder admin, werk), `container` (Linux, squid-profiel dat je al hebt, optioneel met gVisor), `sbx` (Docker Sandboxes met `--clone`, personal Mac), `openshell` (home inference server/lab, L7-beleid), `microvm` (Nix: microvm.nix op Ubuntu/home inference server). Matrix in §5.
6. **Docker Sandboxes (`sbx`) heeft Docker Desktop niet nodig** (docs). Voor werk: Docker Desktop is betaald boven 250 medewerkers of $10M omzet; Colima/Podman zijn gratis; OrbStack is betaald voor commercieel gebruik. Zie §7.4.
7. **Installatie moet één commando zijn.** Voorstel: één repo met (a) een Nix-flake (`packages`, `homeManagerModules.default`, `devShells`, `checks`), (b) een `install.sh --profile home|work` voor niet-Nix, (c) een `pi-harness doctor`-commando. Profielen scheiden werk en privé via aparte `PI_CODING_AGENT_DIR`, aparte secrets en een remote-allowlist. Zie §7.
8. **Werk-Mac (Entra, MDM, mogelijk geen admin, TLS-inspectie):** gebruik `srt` (Seatbelt, geen admin, geen Docker), `NODE_USE_SYSTEM_CA=1` of `NODE_EXTRA_CA_CERTS`, en modelauth via Pi's ingebouwde `azure`-provider (API-key) of Entra-tokens (community-extensies `pi-foundry-auth`, `pi-azure-foundry`, of een `az account get-access-token`-commando). Geen lokale modellen, geen home inference server in dat profiel. Zie §7.5 t/m §7.8.
9. **Nieuwe richting met grootste vertrouwenswinst:** laat de **host-extensie** een ondertekende attestatie schrijven (commit-sha, gate-resultaten, reviewer-verdicts, hash van de config), buiten bereik van de agent, en laat CI die verifiëren. Nu is het evidence-rapport door de agent geschreven. Zie §8, P0-2.
10. **Meten i.p.v. hopen:** het bord zelf toont dat dezelfde harness opnieuw draaien al 24% van de taken laat omslaan. Dus eigen evals met ≥3 pogingen, `pass^3` en kosten per opgeloste taak, plus seeded bugs voor `merge-ready`. Zie §4.9.
11. **Lokaal op de home inference server:** verifieer eerst per model; de beste bronnen zijn derde partijen. `contextWindow` en `maxTokens` expliciet zetten (het bord vond harness-bugs door verkeerde defaults). Lokale modellen mangelen identifiers: laat gates en syntaxcheck dat vangen. Zie §4.8.
12. **Niet gelezen:** je ontwerpdocument (`3fc15f…md`) is een privébestand van jou en mijn lees-tool weigerde het voor subagents. Ik heb de **bundel** wel volledig gelezen (README van 601 regels, die inhoudelijk het ontwerp lijkt te dekken, `core/`, `container/`, `trust/index.ts`, agents, settings). Claims uit het ontwerpdocument dat niet in de README staat heb ik dus niet kunnen toetsen. Laat de hoofdagent die tegen §2 houden.

---

## 1. Bronnen en methode

- Bundel: `/tmp/pi/pi-harness` (README, `core/*.sh`, `container/*`, `agent/extensions/trust/index.ts`, `agent/agents/*`, `agent/settings.json`, `harness/sandbox.json`). Alleen gelezen.
- Primaire bronnen waar mogelijk: Pi-docs (`pi.dev/docs/latest/*`), Pi-changelog en GitHub-release 1.8.0, Hugging Face Space van Joël Niklaus (README, CHANGELOG, live `/api/index` van 6 dec 2026 21:28 UTC), Anthropic-blogs, Docker-docs, NVIDIA/CNCF OpenShell, Node.js-docs, Microsoft Learn.
- Secundaire bronnen (dev.to, blogs, SEO-sites) zijn als zodanig gemarkeerd. Cijfers uit marketingachtige bronnen (o.a. gpuwerk, nodus, agentconn) behandel je als **hypothese**.
- Alles hieronder over de bundel is **statische review**: ik heb niets gedraaid.

---

## 2. Claim-check: wat in README/ontwerp klopt, verouderd of onbewezen is

### 2.1 Harness Leaderboard

| Claim in README | Status vandaag | Bewijs |
|---|---|---|
| "Pi is gedeeld #1 op de Harness Leaderboard" | **Verouderd/onjuist.** Waar op de lanceerdag (5 nov, 3 modellen: Pi gebonden met mini-swe-agent). Niet meer waar: v0.1.9 (20 nov): Pi 49,4%, −3,1 t.o.v. OpenCode, niet gebonden. v0.1.16 (6 dec): Pi 51,1% in **bracket 7**, −2,1 t.o.v. kop, `tied: false`. Bracket 1: Copilot CLI, OpenCode, Kimi Code, mini-swe-agent, Grok Build, DeepSeek Harness. | Live API `harness-hub-harness-leaderboard.hf.space/api/index` (v0.1.16, 2026-12-06T21:28Z); dev.to v0.1.9 (20 nov, secundair); LinkedIn-post Niklaus 5 nov |
| "goedkoopste van de koplopers; OpenCode ~11× duurder per opgeloste taak" | **Onjuist nu.** Lanceerdag: $3,35 vs $0,29 per solve (11,7×), maar een commentator toonde dat dit vooral één Flint-cel is (gepoold ~5×). v0.1.9: $1,11 vs $1,02. v0.1.16: OpenCode $0,76 vs Pi $0,79 per solve; ook Cline ($0,76), Codex ($0,77), OpenHands SDK ($0,67), Mistral Vibe ($0,69) zijn goedkoper. | zelfde bronnen |
| "Hermes ook gedeeld #1" | **Verouderd.** v0.1.16: Hermes in bracket 7 (49,9%). | live API |
| Bron in README | Alleen `pasqualepillitteri.it` (secundair). Vervang door de HF Space + datum + versie. | README §Bronnen |

Aanvullende kanttekeningen die in de README ontbreken:
- Het bord meet **open modellen** (GLM-5.3-Flash, DeepSeek-V4.1-Flash, Flint, Ripple-65B-Preview, Inkling 2 Mini, Qwen4-35B-A3B). Claude/GPT via LiteLLM, waar jij op bouwt, zitten er niet in. Het is zwak bewijs voor jouw setup.
- Pi is gemeten op **1.2.0**; jij draait 1.7/1.8.
- Ruis: dezelfde harness opnieuw draaien laat 24,1% van de taken omslaan; een andere harness 27,1% (v0.1.9). Het harnesseffect is klein ten opzichte van model en ruis. Het bord publiceert daarom ook "solved on all 3 attempts" (`pass_all3`), de maat voor onbeheerd werk. In v0.1.16 is dat voor Pi 32,8% tegen 35,3% voor OpenCode.
- Context uit de live data (v0.1.16, 20 harnesses): Claude Code staat ook in bracket 7 (50,7%, $1,04/solve), Codex 49,9%, Hermes 49,9%, **oh-my-pi** (Pi-fork) 47,7% in bracket 13. Pi's betrouwbaarheidsmaat `pass_all3` is 32,8% (CI 30–35) en de rerun-flip 24,0%; Pi's 95%-CI (48,7–53,6) overlapt met alle koplopers. Het verschil met de kop is dus klein en niet statistisch hard.
- Harnessbugs die het bord vond zijn de echte les: verkeerde default contextvensters, stille reply-caps, compactie die nooit vuurt. **Zet altijd `contextWindow` en `maxTokens` expliciet** in `models.json`.
- Er is een HF-eigen derivaat **oppi** (Younes Belkada, Pi 1.2.0 + één extensie die Pi's vier tools en systeemprompt vervangt: shell stopt standaard na 300 s zonder achtergrondservers te doden, lange output behoudt begin en einde, edit-resultaten tonen de gewijzigde regels, kortere prompt). "Draait verborgen tot eigen release" (bord-changelog, 27 nov). Volg dit; het zijn precies de tool-ontwerpverbeteringen die je zelf in een extensie kunt zetten.
- Microsoft Research's **FreeHand** (arXiv 2612.02442, 1 dec 2026; ~200-woorden prompt, één bash-tool, zelf-beheerd geheugenbestand, kostenmeter) claimt hoger en ~49% goedkoper dan Codex, Claude Code, Gemini CLI, OpenCode, Pi en DeepSeek Harness, maar de voorsprong **keert om bij zwakkere modellen** (secundaire samenvatting agentconn, 5 dec; paper niet volledig door mij gelezen). Het ondersteunt "minimale harness + afgedwongen grenzen" maar bewijst niets over jouw guards.

**Aanbeveling:** herschrijf README §1 tot: "Pi gekozen om (1) MIT en klein, (2) extensie-API met `tool_call`-blokkade en `agent_before_settle`, (3) minimale prompt, (4) goede prijs/kwaliteit op het bord (bracket 7, −2 punt t.o.v. kop, binnen 1 CI-breedte van vele). Niet gekozen op basis van rang." Plus datum, versie en link naar het levende bord.

### 2.2 Overige claims

| Claim | Status | Opmerking |
|---|---|---|
| Pi-extensie-API: `agent_before_settle` kan een run laten doorgaan | **Klopt** (Pi docs, extensions). Let op: elke aanroep kan **één** vervolg afdwingen; onvoorwaardelijke `continue: true` kan eindeloos lopen. Jouw 5-pogingen-cap past hierbij. | pi.dev/docs/latest/extensions |
| Pi-codemode: QuickJS zonder fs/netwerk, alleen output in context, tool calls via de pipeline | **Klopt** (docs: 256 MB VM, max 2 workers per proces, output default 10k tokens). Nested calls lopen via `ctx.executeTool`, dus door jouw `tool_call`-guard; jij hebt dat getest. | codemode.md |
| Pi's eigen docs raden hele-proces-isolatie aan | **Klopt.** "Project trust is geen sandbox"; `AGENTS.md`/`CLAUDE.md` laden **ongeacht** project trust. Dat is een prompt-injectiekanaal in een ongetrouwde repo. | pi.dev/docs/latest/security |
| Pi biedt kant-en-klare Docker Sandboxes- en OpenShell-profielen | **Bestaat al:** `sbx run --kit docker.io/sbx/pi-kit:latest pi` en `openshell sandbox create --name pi-sandbox --from pi -- pi`. Je eigen `container/sbx` en `container/openshell` zijn dus een tweede variant; overweeg de officiële kits als basis. | pi.dev/docs/latest/containerization |
| "Anthropic haalde >80% van de Claude Code-systeemprompt weg zonder kwaliteitsverlies" | **Klopt** (Thariq Shihipar, 24 jul 2026: "no measurable loss on our coding evaluations", voor Claude Opus 5/Fable 5). Geldt voor die modellen, niet voor open modellen. | claude.com/blog/the-new-rules-of-context-engineering… |
| Anthropic *Harness design for long-running application development* | **Bestaat** (24 mrt 2026): planner/generator/evaluator, context-resets vs compactie. | anthropic.com/engineering |
| "OpenCode: Console-breach en stil gepatchte RCE" | **Klopt, met nuance.** RCE (Pillar Security, 19-20 okt 2026): kwaadaardige remote MCP-server kon via OAuth-handshake code uitvoeren, alleen Windows/WSL; gepatcht in 1.18.33 zonder CVE. De Console-breach is een apart incident. Voor Mac/Linux was de RCE niet van toepassing; "11× duurder" zie hierboven. | infosecurity-magazine.com 20 okt 2026 |
| Hermes/Kimi "afgevallen" om vendor-risico | Beoordeling, geen feit. Kimi staat op bracket 1 van het bord. Houd de afweging, maar noem het als risicobeslissing. | |
| "gitleaks 8.30.1", "semgrep 1.188.0", "pi-lsp 0.49.13" vastgepind | Niet geverifieerd door mij. Bij elke herbouw nakijken. | |
| "Docker Sandboxes eist `agent`-gebruiker met sudo, custom secrets experimenteel" | **Klopt** (docs: "agent draait non-root met sudo; de hypervisor is de grens"). Maar **clone-modus** (`--clone`) lost jouw zorg over schrijven in `.git`/hooks op. Zie §4.4. | docs.docker.com/ai/sandboxes/security/isolation |
| "Landlock kan binnen een schrijfbare map geen submap read-only maken" (OpenShell) | Plausibel, niet door mij geverifieerd. De schema-referentie (`filesystem_policy.read_only`) kent per pad regels; test dit met `include_workdir`. | |
| OpenShell-docs-URL's in README | OpenShell is op **9 nov 2026 CNCF Sandbox-project** geworden en verhuist naar GitHub-org `ai-openshell`; beleid gaat naar **Cedar**; `network_policies` krijgen daarnaast `network_middlewares`. Verwacht schema-churn: pin versie. | nvidia.github.io/OpenShell-Research (9 nov 2026) |
| "Apache Magpie niet beoordeeld" | Nu wel te beoordelen: Magpie is **geen sandbox-runtime**, maar een ASF-raamwerk voor agent-governance: `agent-guard` (PreToolUse; Pi ondersteund, experimenteel), `agent-isolation` (srt-gebaseerd, ook voor Pi), `egress-gateway` (allowlist-proxy), `container-gateway` (policy-proxy voor de docker/podman-socket), `adversarial-review`, `sandbox-lint`, `skill-evals`. Waardevol als **ideeënbron en vergelijking**, niet als vervanging. | magpie.apache.org/docs |

### 2.3 Mijn bevindingen in de bundel (code-review)

| # | Bevinding | Waar | Ernst |
|---|---|---|---|
| F1 | **Gate-waiver:** de agent mag een alinea in `.pi/gate-waiver` schrijven; de gate laat dan door ("shown to the user"). Bij onbeheerde runs is er niemand die het ziet vóór merge-ready. | `core/quality-gate.sh` r.40-45 | Hoog (voor "deterministisch") |
| F2 | **Gate-state schrijfbaar door de agent:** `last_pass` en `session_baseline` staan in `.git/agent-harness/`; alleen `.git/hooks` en `.git/config` zijn onschrijfbaar. Een agent met repo-schrijfrechten kan een fingerprint "voor-pass" maken. Realistisch laag, maar het breekt de claim "afgedwongen". | `core/lib.sh` `state_dir`, `trust/index.ts` `denyWrite` | Midden |
| F3 | **Evidence-rapport is agent-geschreven** (`.pi/evidence/<branch>.md`); CI draait wel `gates.sh full` opnieuw (goed), maar reviewer-verdicts worden niet door CI gecontroleerd. | README §6 | Midden |
| F4 | **LiteLLM-key leesbaar voor de agent in de container:** `apiKey: "!cat /run/secrets/litellm_key"` en hetzelfde uid. `PI_TRUST_SANDBOX=off` in de container, dus `cat /run/secrets/litellm_key` in bash lukt, tenzij de guard het blokkeert (de regex voor "secrets lezen" kende dit pad waarschijnlijk niet). Mitigatie nu: virtual key met budget en modelbeperking. | `container/compose.yaml`, `models.container.json` | Midden |
| F5 | **Delegate-kindproces erft volledige omgeving** (`env: {...process.env, …}`) en laadt alle gebruikersextensies/-packages. Reviewers hebben dus dezelfde env (incl. eventuele tokens) en laden `pi-lsp`. | `trust/index.ts` r.~381-392 | Midden |
| F6 | **Egress:** squid `dstdomain` laat alles toe op `allowlist.txt` voor poorten 443 en 8000 (voor *alle* hosts). `github.com`, `.githubusercontent.com`, `pypi.org`, `registry.npmjs.org` zijn breed schrijf-/leesbare kanalen (bijv. GET met data in pad of querystring naar een door aanvaller beheerde repo of pakketnaam). Zonder TLS-inspectie of L7-regels niet te vernauwen. | `container/egress/*`, `harness/sandbox.json` | Midden |
| F7 | **Te testen hypothese:** squid's `dstdomain` doet bij IP-literals een omgekeerde DNS-lookup (volgens squid-documentatie). Een aanvaller met controle over zijn eigen PTR-record zou "github.com" kunnen claimen. Ik heb dit niet getest. Voeg een test toe: `CONNECT 93.184.216.34:443` moet 403 geven, en blokkeer IP-literals expliciet. | `squid.conf` | Onbekend |
| F8 | **Uitzondering `unsandboxedCommands`:** `git push/fetch/pull/clone/ls-remote`, `glab`, `gh` draaien buiten srt met jouw credentials. De guard dekt ~15 optie-vormen met regex; je erkent zelf dat tekst-matching intentie niet ziet. | `harness/sandbox.json`, `core/guard-bash.sh` | Midden (maar met getypeerde tools te elimineren) |
| F9 | **tmpfs `exec` op `/tmp` en `~/.cache`** in de agentcontainer: bewuste afweging (gedocumenteerd). Overweeg `noexec` + gescheiden build-dir als je nuttiger wilt. | `compose.yaml` | Laag |
| F10 | **Reviewers zien dezelfde repo en eventuele agent-samenvatting**; onafhankelijkheid is groter als ze alleen *diff + spec + testcommando* krijgen en nooit het bouwer-narratief. In `delegate` hangt dat van de prompt af. | `agent/agents/*.md`, AGENTS.md "Delegation" | Laag-midden |
| F11 | **Model-/cache-gedrag:** Anthropic (Lance Martin, *Harnessing Claude's intelligence*) adviseert géén model te wisselen binnen een sessie (cache is model-specifiek); gebruik een subagent voor een ander model. Jouw delegate doet dat al. Zorg dat `/model` wisselen midden in een sessie niet de standaardroute is. | README §6 | Info |
| F12 | `pi-lsp` en language servers draaien buiten de sandbox in het Pi-proces (je noemt het in §8 punt 1). In het container-profiel is het gedekt; op host niet. | README §8 | Bekend |

---

## 3. Pi: actuele staat (6 dec 2026)

| Onderwerp | Stand | Bron/datum |
|---|---|---|
| Versies | 1.6.0 (20 nov), 1.7.0 (27 nov), **1.8.0 (3 dec)**: wekelijkse minors. Pakket `@earendil-works/pi-coding-agent` (was `@mariozechner/...` tot rond 0.7x). Repo `earendil-works/pi`. | GitHub releases, pi.dev/changelog |
| 1.8.0 | MCP 2026-07-28 (stateless), `mcp.json`-schema, `pi.appendUsage()` (subagent-kosten tellen mee in footer), llama.cpp-router-modellen in `/model`. Breaking: `getShellConfig()` op Windows, `SessionManager.open()` zonder `sessionDir` maakt sessies nu in de default dir van de **cwd van de sessie**. | release notes 3 dec |
| Extensie-API | Events: `session_start`, `before_agent_start`, `context`, `tool_call` (blokkeren/muteren), `tool_result`, `turn_end`, `agent_end`, **`agent_before_settle`**, `agent_settled`, `session_before_compact`, `project_trust`, model- en input-events. Tools, commando's, providers, virtuele modellen, **MCP-servers** registreerbaar; `pi.exec`, `pi.setActiveTools`, `ctx.newSession/fork/compact/getContextUsage`. | docs/extensions |
| Project trust | Beschermt `.pi/settings.json`, `.pi/mcp.json`, `.pi/extensions|skills|prompts|themes`, `.pi/SYSTEM.md`, project `.agents/skills`. **Niet** AGENTS.md/CLAUDE.md. Print/JSON/RPC-modus: `--approve`/`--no-approve` expliciet zetten; `defaultProjectTrust: "always"` laadt alles. | docs/security |
| Codemode | Ingebouwd, standaard uit; QuickJS-WASM, geen fs/netwerk/timers; tools als `tools.<naam>()`; losse npm-lib `@earendil-works/pi-codemode`. | docs/codemode.md |
| MCP | Ingebouwd sinds 0.99; `pi mcp add/list/login`; `-l` schrijft naar `.pi/mcp.json` (alleen in vertrouwde projecten). `pi mcp list` exit 1 bij onbereikbare server: goede preflight. | docs, orbi.build (5 nov) |
| Isolatiemethoden volgens Pi | Plain Docker, Docker Sandboxes, OpenShell, Gondolin (host-Pi, tools in QEMU-microVM; commando's erven host-env). | docs/containerization |
| Subagents | Niet ingebouwd; voorbeeldextensie (aparte `pi`-processen, `agentScope` standaard alleen user-level) en community: `pi-subagents` (jwu; `maxDepth`, `session: fork`), `pi-interactive-subagents` (tmux, **whitelist-only**: kind start met `--no-extensions` + `--tools`, spawn-allowlist per agent). Jouw `delegate` (max 6, niet genest, worktree-isolatie) hoort in dezelfde familie. | GitHub READMEs |
| Azure | Ingebouwde provider `azure` (hernoemd van `azure-openai-responses` in 1.0.3, 5 okt): Responses API voor OpenAI-modellen, Chat Completions voor Foundry-modellen; env `AZURE_OPENAI_API_KEY`, `AZURE_OPENAI_BASE_URL` of `…_RESOURCE_NAME`, `…_DEPLOYMENT_NAME_MAP`. Entra: community `pi-foundry-auth` (alleen Entra, `@azure/identity`, Pi ≥0.84), `pi-azure-foundry` (key of Azure-identity; ontdekt deployments, routeert Anthropic-deployments naar `/anthropic/v1/messages`). | docs/providers.md, pi.dev/packages, GitHub |
| Observability-packages | `pi-otel` (Aspire-klaar), `@leocavalcante/pi-otel` (alleen metadata), `@the-agency/pi-observability` (OTel GenAI-spans). Alle community: lees, pin, test. | pi.dev/packages |
| Nix | `numtide/llm-agents.nix` pakketteert o.a. `pi`, `pi-acp`, `claude-code`, `codex`, `opencode`, **`sandbox-runtime`**, `docker-sbx`, `nono`, `fence`; platformen x86_64-linux, aarch64-linux, **aarch64-darwin**; binaire cache `cache.numtide.com`; daily updates. Versie van `pi` daar niet gecontroleerd. | README op GitHub |

**Gevolgen voor de bundel**
- Bump naar 1.8.0 en draai `selftest.sh`; documenteer de wekelijkse cadans (bump per maand, niet per week).
- Gebruik `ctx.getContextUsage()` + `ctx.newSession()` + je `handoff`-skill voor een **automatische context-reset** (zie §4.7).
- Gebruik `pi.appendUsage()` voor delegate-kosten.
- Gebruik `registerMcpServer` i.p.v. een los `mcp.json` als je MCP-config centraal en onschrijfbaar wilt hebben.
- `project_trust`-event: laat je extensie zelf beslissen (bijv. alleen trusten als de remote in de profiel-allowlist staat). Dit is een goedkope, harde profielscheiding (§7.9).


---

## 4. Per component: sterkste opties en alternatieven

Leeswijzer: **Aanbevolen** = wat ik zou kiezen voor jouw situatie. **Gevestigd** = breed gebruikt en gedocumenteerd door een primaire bron. **Hype/onbewezen** = hou onder observatie.

### 4.1 Gates en afdwinging ("Stop-hook")

- **Gevestigd:** een Stop-/settle-hook die checks draait en bij falen de agent laat doorgaan (Claude Code: exit code 2 op Stop; Pi: `agent_before_settle`). Jij gebruikt dit al, met begrensd aantal pogingen. Goed.
- **Gat:** waiver en state (F1, F2). Aanbevolen: (1) `PI_GATE_WAIVER=off` in onbeheerde modus en in het container-profiel; (2) waiver alleen toegestaan als een **mens** het via `ctx.ui.confirm`/notify goedkeurt, anders niet; (3) gate-state en -resultaten door de **host-extensie** opslaan buiten de sandbox (in `$PI_CODING_AGENT_DIR/state/<repo-hash>/`, `denyRead`+`denyWrite` voor de agent), niet in `.git`.
- **Mutation testing in de volledige gate (ontbreekt nu):** Python `mutmut` of `cosmic-ray`, JS/TS `Stryker`, Rust `cargo-mutants`. Beperk tot gewijzigde bestanden (diff-mutation) en stel een drempel in die alleen op `full` telt. Reden: LLM-geschreven tests zijn vaak zwak; coverage zegt weinig, mutation score wel. Gevestigd in tooling, jonge toepassing in agent-gates.
- **Typecheck/syntaxcheck na elke edit** (naast formatter in `post-edit`): vangt de identifier-mangling van lokale modellen vroeg (§4.8).
- **Spec- en testmanipulatie:** je `diff-smells` zoekt skip/xfail/weakened asserts. Voeg toe: **testbestanden in het diff mogen alleen groeien of door een mens gewijzigd worden** (vergelijk aantal asserts, `@pytest.mark.skip`, `.only`, `--passWithNoTests`).

### 4.2 Bash-guard en getypeerde tools

- Jouw `guard-bash.sh` (regex, ~15 regels voor git-optie-injectie) is solide voor wat het is. Anthropic zegt het in *Harnessing Claude's intelligence* expliciet: voor acties met een securitygrens verdient een **dedicated tool met getypeerde argumenten** de voorkeur, want bij bash krijgt de harness alleen een string. Reversibiliteit is het criterium.
- **Aanbevolen (P0-4):** vervang de `unsandboxedCommands`-uitzonderingen door vier host-uitgevoerde tools in de extensie: `vcs_fetch(remote?)`, `vcs_push(branch)` (alleen naar een branch met prefix `agent/`, nooit force, nooit tags), `mr_open(title, body)` (via `glab`/`gh` met vaste argv), `vcs_clone(url)` (alleen allowlist). De extensie bouwt `argv` zelf (geen shell), draait buiten de sandbox met het token, en logt. Dan kan `bash` nul netwerk en geen tokens hebben, en vervalt F8.
- **Alternatief/aanvulling:** een tweede model beoordeelt het commando (Claude Code auto-mode: classifier die leest wat de gebruiker vroeg en de actie beoordeelt). Anthropic meldt in auto-mode-post ~0,4% fout-positief en 17% gemiste echt-gevaarlijke acties in eigen test; het is dus **een extra laag, geen grens**. Voor Pi: eigen `tool_call`-hook met een klein lokaal model is mogelijk; dat is meer risico dan winst bij jou omdat je al een sandbox hebt.
- **Magpie `agent-guard`** (Apache, PreToolUse-hook, Pi experimenteel) kun je bekijken voor beleidsformaat; niet nodig.

### 4.3 Trust, project-instructies en prompt-injectie

- Pi: `AGENTS.md`/`CLAUDE.md` in een ongetrouwde repo wordt altijd geladen. Jouw `trust`-extensie merkt dit al (`protectedPaths`); controleer dat je ook **banner + lijst van geladen contextbestanden** toont bij een niet-getrouwde repo, en dat in `-p`-modus `--no-approve` het default is.
- Overweeg `context`-event om tool-output te taggen als onbetrouwbaar (OpenAI/Anthropic-adviezen: "treat tool output as data"). Het helpt beperkt; de sandbox + egress doen het echte werk.

### 4.4 Sandboxing: opties, sterkte, afweging

| Optie | Laag | Sterkte | Past bij | Opmerkingen (bron) |
|---|---|---|---|---|
| **Anthropic sandbox-runtime (`srt`)** | OS-proces: Seatbelt (macOS), bubblewrap (Linux), fs + domeinfilter via lokale proxy | Midden. Geen kernelgrens; netwerk via proxy. Geen admin nodig op macOS. Beta/research preview. | Werk-Mac, snelle lokale dev, jouw huidige default | Open source; in llm-agents.nix als `sandbox-runtime`. Op Ubuntu 24.04+ kan bwrap falen door `apparmor_restrict_unprivileged_userns` (bekend verschijnsel; **testen** op jouw box). Gedrag achter corporate proxy met TLS-inspectie: **niet geverifieerd**. |
| **macOS Seatbelt rechtstreeks (`sandbox-exec`)** | OS | Midden-laag | idem | Apple heeft het gedeprecieerd maar het wordt nog gebruikt (srt, Codex). Eigen profielen schrijven is foutgevoelig; liever srt. |
| **Landlock + seccomp + netns (OpenShell)** | OS + L7-proxy | Midden-hoog; per-pad en per-methode HTTP-beleid, credential-placeholders | home inference server/lab, Linux | NVIDIA, **CNCF Sandbox 9 nov 2026**; beleid verhuist naar Cedar; schema-churn. Kit voor Pi bestaat. |
| **Docker/Podman container, gehard** (read-only rootfs, cap_drop ALL, no-new-privileges, internal netwerk + squid) | Container (gedeelde kernel) | Midden-hoog bij goede config | Ubuntu/home inference server, wat jij nu hebt | Jouw compose is hier goed. Voeg `--runtime=runsc` toe voor gVisor. |
| **gVisor (`runsc`)** | Userspace-kernel | Hoog tegen kernel-exploits; trager op syscall-zware workloads; geen GPU-passthrough in agent-container nodig | Linux-host (Ubuntu), cloud | Alternatief voor microVM op machines zonder KVM-geneuzel. |
| **Docker Sandboxes (`sbx`)** | **microVM per sandbox**, eigen Docker-daemon, host-proxy met credential-injectie, `--clone` (werkt op een kopie van de repo) | Hoog | Personal Mac, Linux met KVM | Gratis CLI; géén Docker Desktop nodig; macOS 14+ Apple silicon via `brew install docker/tap/sbx` (Linux/Windows: controleer docs); account-login nodig. `--clone` **lost F2/hooks-probleem op**. `sbx --cloud` stuurt code naar Docker-cloud (alleen privé). |
| **Firecracker/Kata/libkrun (E2B, microsandbox, microvm.nix)** | microVM | Hoog | Ubuntu/home inference server met KVM; Nix-gedreven | NixOS-microVM's passen bij jouw Nix-stijl, maar zijn de meeste eigen bouw. Beoordeel pas na P0/P1. |
| **Apple `container`** | VM per container, macOS 26+ | Hoog | Mac op macOS 26+ | Nieuw (2025/26). Geen compose; egress-sidecar-patroon moet je zelf herbouwen. |
| **Lima/Colima + Docker/Podman** | VM + container | Midden-hoog | Mac zonder Docker Desktop | Gratis; beheer door jou; op een MDM-Mac kan virtualisatie door beleid zijn geblokkeerd. |
| **devcontainer (Anthropic referentie met iptables-firewall)** | Container | Midden | Team-standaardisatie | Standaard open netwerk; alleen veilig met jouw firewall. |
| **Gondolin (Pi-docs)** | host-Pi, tools in QEMU-microVM | Midden-hoog | Alleen tools isoleren | Commando's erven host-env, dus secrets-hygiëne nodig. |
| **Nix-wrappers (`nono`, `fence`, nixpak) uit llm-agents.nix** | bwrap-achtig | Midden | NixOS/home-manager | Declaratief; kwaliteit per project verschillend. |
| **Volledige VM (Lima/Tart/UTM) / aparte machine** | VM | Hoogst | Onbeheerde nachtruns | home inference server als dedicated "agent host" is feitelijk dit. |

**Aanbeveling:** houd je gelaagdheid (host-extensie als policy-punt + sandbox eronder), maar maak de sandbox een **backend-keuze** (§5) en voeg `sbx --clone` en gVisor toe. De `trust`-extensie blijft de enige policy-bron.

### 4.5 Egress en secrets

**Egress**
- **Gevestigd:** default-deny, allowlist op domein, geen directe route (internal netwerk), alleen via proxy (jij: squid). 
- **Beter:** L7-beleid (OpenShell: methode+pad per host, bijv. `GET api.github.com/repos/<jij>/*`) of **twee-fasen-netwerk**: fase 1 "install" (registries toegestaan, geen code van de taak draait), fase 2 "werk" (alleen model-gateway). Eenvoudig te implementeren met twee squid-allowlists en een `pi-harness prepare` stap. Lock-files + `--frozen`-installs maken fase 2 meestal mogelijk.
- **Verwijderen/versmallen:** `.githubusercontent.com`, `github.com` (in fase 2 alleen indien nodig voor `vcs_*`-tools, die toch host-zijdig lopen); package-registries alleen in fase 1.
- **Test F7** (IP-literal CONNECT, DNS-rebinding, `Host`-header-mismatch), plus HTTP/2/ALPN en DoH (`dns.google` mag nooit op de lijst).
- **Audit:** squid `access_log` naar een bestand dat de agent niet kan lezen (je doet dit deels); voeg een dagelijkse samenvatting toe aan de observability-laag (§4.10).

**Secrets**
- **Gevestigd (Docker sbx, OpenShell):** de agent ziet een **placeholder**; een host-side proxy vervangt die door de echte key bij uitgaand verkeer naar de toegestane host. De agent kan de key dan niet lekken omdat hij hem nooit heeft.
- **Voor jou (F4):** zet LiteLLM als sidecar in het *interne* compose-netwerk en geef de agent **geen key** (LiteLLM-virtual-key alleen server-zijdig, of de agent krijgt een korte-leven key per run via `litellm /key/generate` met `duration`, `max_budget`, `models`). Dat is eenvoudiger dan placeholder-proxying en voldoende.
- **Werk:** geen API-keys op schijf (Keychain/`az`-sessie), korte tokens, in de container alleen via gateway (§7.7).
- **Nix:** secrets nooit in de store; `sops-nix`/`agenix` (Linux), macOS Keychain (Mac). Pi's `apiKey: "!cmd"` leest tijdens runtime, past hierbij.

### 4.6 Verificatie, onafhankelijke review, adversary

- **Gevestigd:** een evaluator met schone context scheiden van de bouwer (Anthropic harness-design, mrt 2026: planner/generator/evaluator; "agents prijzen hun eigen werk uitbundig"), read-only, en bij voorkeur andere modelfamilie. Jouw `spec-verifier`, `test-adversary` (throwaway worktree), `review`-agents volgen dit.
- **Verbeteringen:**
  1. Reviewer krijgt **alleen** `diff + spec + commando's om te verifiëren`; niet het bouwer-narratief (F10). Dwing dit af in `delegate` (parameter `context: "diff-only"`).
  2. Verdicts **machineleesbaar** (JSON: `verdict`, `evidence[]` met bestand:regel + commando + uitvoer-hash) en door de host-extensie opgeslagen (attestatie, P0-2).
  3. **Kalibreer reviewers met seeded bugs** (§4.9): een reviewer die geplante fouten niet vindt is geen gate.
  4. Voor lokale modellen: gebruik ze als **tweede-mening verkenner** met goedkope runs, niet als enige blocker.
  5. Kind-proces: `--no-extensions -e <trust>` + omgeving schoonmaken (F5), zoals `pi-interactive-subagents` (whitelist-model).
- **Magpie `adversarial-review`** (Apache) is een uitgewerkt voorbeeld van hetzelfde idee; lees het voor structuur.

### 4.7 Geheugen, context en kennis

- **Gevestigd:** (a) AGENTS.md kort, met alleen "gotchas" (Anthropic jul 2026: licht houden, progressive disclosure, geen voor-de-hand-liggende dingen); (b) skills voor procedures; (c) bestand-gebaseerd geheugen dat de agent zelf schrijft (Anthropic: "memory folder", Opus 4.x schrijft inzichten i.p.v. transcripts); (d) compactie + (e) **context-reset met handoff** voor lange taken (Anthropic mrt 2026; bij Opus 4.5+ was reset zelf "dead weight" geworden bij sommige modellen: **test per model**).
- Jouw bouwstenen: `handoff`-skill, `memory/remember`, FTS5 + eigen embeddings (cosine in stdlib, RRF k=60). Redelijk voor kleine kennisbanken (<~50k chunks).
- **Verbeteringen:** 
  - `session_before_compact`-hook die structuur afdwingt (open taken, beslissingen, verifieerbare feiten, bestandslijst) i.p.v. vrije samenvatting.
  - Automatische reset: bij `ctx.getContextUsage()` > ~70% en afgeronde subtaak: schrijf handoff, `ctx.newSession()` met handoff als eerste bericht. Test op cache- en kwaliteitseffect met eigen evals.
  - Memory schrijven alleen via een tool die entries valideert (datum, bron, project); verwijderen van oud geheugen met TTL/"laatst bevestigd".
  - **Zoeken op schaal (optioneel):** `qmd` (hybride BM25+vectoren+rerank, lokaal) of `sqlite-vec` i.p.v. cosine in Python; alleen nodig als je NAS-brede kennis wilt indexeren. Embeddings lokaal op de home inference server (bijv. een Qwen-embedding model) voor privé; **niet** voor werkkennis.
- **Cachehygiëne:** model niet midden in sessie wisselen; tools niet dynamisch toevoegen/verwijderen (Anthropic, cache-prefix). Jouw `setActiveTools` in plan-mode breekt de cache bewust: acceptabel, maar meet het.

### 4.8 Lokale modellen op de home inference server

- home inference server-feiten (local hardware, 128 GB unified, ~273 GB/s bandbreedte) maken **MoE-modellen met weinig actieve parameters** de sweet spot; dichte 27-30B-modellen zijn bandbreedtegebonden en traag. Bronnen zijn derde partijen (gpuwerk okt 2026, patriotconsulting sep 2026, NVIDIA-forums): behandel tokens/s-getallen als indicatie; meet zelf.
- Je `models.example.json` noemt Qwen3.6-35B-A3B en -27B. Controleer of er inmiddels een nieuwere Qwen-generatie is (de bronnen noemen 3.8) en draai je eigen eval (§4.9) vóór je omschakelt.
- **Serveren:** vLLM (container, NVFP4/AWQ), llama.cpp (router-modellen worden in Pi 1.8.0 in `/model` getoond), of SGLang. Zet `contextWindow`, `maxTokens` en `compat` expliciet. Gebruik een prefix-cache (vLLM `--enable-prefix-caching`).
- **Bekend risico:** lokale modellen mangelen identifiers in edits; harnesses die verifiëren (typecheck, tests) winnen. Dat versterkt P1-gates (syntax+typecheck bij elke edit).
- **Rolverdeling die werkt:** cloud-model als bouwer; lokaal model als verkenner/summarizer/embedding/secundaire reviewer; nooit werkcode of werkkennis naar de home inference server als dat tegen bedrijfsbeleid is (profielscheiding, §7.9).
- Netwerk: home inference server-endpoint alleen via LiteLLM-gateway met virtual keys; mTLS of Tailscale ACL als extra laag.

### 4.9 Evals voor de harness zelf

- **Gevestigd/geleerd:** HF's leaderboard gebruikt Harbor-taken (Terminal-Bench 2.1, Deep-SWE), 3 pogingen, publiceert CI's, `pass_all3` en kosten per solve, en vond dat 24% van de uitkomsten bij een herhaalde run omslaat. Eén run per wijziging is dus ruis.
- **Aanbevolen `evals/`-map in de repo:**
  1. **Seeded-bug-suite** voor `merge-ready`/reviewers: 20-40 kleine repo's met geplante fouten (off-by-one, ontbrekende auth-check, zwakke test, SQL-injectie, secrets in diff). Metrics: recall, vals-positief.
  2. **Guard-tests** (heb je deels: `selftest.sh`, `test/*`): breid uit met een corpus van bekende bypasses.
  3. **Taken uit eigen repo's** (10-30), uitgevoerd met `pi -p` in het container-profiel, 3 pogingen, metrics: `pass^3`, kosten (LiteLLM-spend), tijd, aantal gate-retries.
  4. Draai bij elke **Pi-bump, modelwissel en wijziging aan AGENTS.md/skills**. Wijzigingen aan prompt/skills zonder eval zijn gokken (Anthropic: verwijder wat niet meetbaar helpt).
- Trajectory-analyse op "valsspelen" (testbestanden aanpassen, gates omzeilen): het bord heeft hiervoor `atif-scan`-achtige tooling; jouw `diff-smells` is de lichte variant.

### 4.10 Observability en kosten

- **Minimaal (P2):** de `trust`-extensie schrijft een **audit-JSONL** per sessie buiten de sandbox: tool_call-besluiten (allow/deny + reden), gate-resultaten, delegate-start/eind, model+tokens, kosten, waiver-pogingen. Zie ook Anthropic: getypeerde tools geven "structured arguments to log, trace and replay".
- **Optioneel:** OTLP-export (GenAI-semantic conventions) naar Aspire-dashboard, Phoenix of Langfuse. De bestaande `pi-otel`-packages kun je gebruiken maar zijn community: pinnen en lezen, of 100 regels zelf schrijven.
- **Kosten:** LiteLLM spend-logs per virtual key is de waarheid; Pi-footer + `pi.appendUsage()` voor subagents. Stel per run een budget in (`max_budget` op de key).
- **Alerting:** hoeveelheid denied tool_calls of egress-denials per run > drempel → notify (je `notify.ts` bestaat).

### 4.11 Parallelle agents, worktrees, achtergrond/cloud

- **Gevestigd:** git worktrees per agent, eigen poort/DB-namen, `.worktreeinclude`-achtig bestand om `.env.example`/caches te kopiëren; planner/worker boven peer-swarm (Cursor: swarms lossen snelheid op, geen intelligentie). 
- **Combineer met `sbx --clone`:** elke taak een eigen microVM met eigen kopie; geen worktree-collisions op host.
- **Pi-specifiek:** `delegate` gebruikt al throwaway worktrees voor de adversary. Je README noemt worktrunk/herdr/cmux (door mij niet onderzocht). Houd één tool; `git worktree` + tmux is voldoende.
- **Achtergrond/cloud-agents:** home inference server of Ubuntu-box als "agent host" met systemd-service die `pi -p`-taken uit een queue draait in het container- of OpenShell-profiel, resultaten als branch + attestatie. Voor werk: geen cloud-agents tenzij door IT goedgekeurd.

---

## 5. Sandbox-beslismatrix per machine

| Machine | Default `PI_SANDBOX` | Alternatief | Notities |
|---|---|---|---|
| Personal Mac (admin) | `sbx` (`--clone`) | `srt`, Colima+container | Apple silicon + macOS 14+. Docker Desktop niet nodig. |
| Mac mini (always-on) | `sbx` of `container` (Colima) | `srt` | Als agent-host voor lange runs. |
| Ubuntu-box | `container` + gVisor | `srt` (bwrap + AppArmor-regel), microvm.nix | Controleer userns-beperking. |
| home inference server | `openshell` of `container` | microvm.nix | Draait ook vLLM; agent in aparte container met eigen netwerk. NVIDIA-ondersteuning voor OpenShell. |
| NAS | geen agent | n.v.t. | Alleen opslag/kennisbank; geen code-uitvoering door agent. |
| Werk-Mac | **`srt`** | `sbx` indien IT/MDM het toestaat en bedrijfsbeleid geen account-login bij Docker verbiedt | Zie §7.5. |

---

## 6. Gap-analyse t.o.v. de bundel

| Onderdeel | In bundel | Huidige sterkste praktijk | Gap/actie |
|---|---|---|---|
| Instructies | Korte `AGENTS.md`, skills | Idem (Anthropic jul 2026) | Controleer lengte; verplaats gotchas naar `AGENTS.md` per repo; test elke regel in evals |
| Skills | 8 skills | Progressive disclosure, `.agents/skills` | OK. Voeg `skill-evals` toe (Magpie-idee) |
| Gates | `quality-gate`, `run-gates`, `diff-smells` | + mutation testing, test-oppression, signed attestations | P0-1,2; P1-gates |
| Guard | Regex + srt | + getypeerde tools voor push/MR | P0-4 |
| Sandbox | srt, compose+squid, sbx, OpenShell | + backend-schakelaar, `--clone`, gVisor | P1 |
| Egress | Squid, allowlist | + fasen, L7, IP-literal-test | P0-3, P2 |
| Secrets | `!cat /run/secrets` | Placeholder/sidecar zonder key | P0-3 |
| Reviewers | 4 agents, delegate | diff-only context, JSON-verdicts, seeded-bug-kalibratie | P1/P2 |
| Memory/search | FTS5 + cosine | qmd/sqlite-vec optioneel, auto-reset, compact-structuur | P2 |
| Evals | selftest, e2e, stack | Harbor-achtig, seeded bugs, pass^3, kosten | P2 |
| Observability | notify | audit-JSONL + OTLP + spend | P2 |
| Parallel | delegate + worktree | + `sbx --clone` per taak | P2 |
| Install | `install.sh` (jq-merge) | Nix flake + HM-module, profielen, `doctor` | **P1 (zie §7)** |
| Werkprofiel | Niet aanwezig | Azure/Foundry, Entra, CA, geen lokale modellen | **P1** |
| Versie-management | Pi 1.7.0 vastgepind | Bump naar 1.8.0, maandelijkse batch | P0-0 |
| Documentatie | README met leaderboard-claim | Gecorrigeerde claims + datum | P0-0 |


---

## 7. Installatie en onboarding (privé én werk)

### 7.1 Ontwerpdoelen

1. **Eén commando per situatie**, idempotent, zonder interactieve vragen buiten sign-in.
2. **Eén bron van waarheid** (de repo), **profielen** voor verschillen (`home`, `work`, later `ci`), niet twee forks.
3. **Geen admin vereist** voor het werkprofiel; geen Docker vereist; geen lokale modellen vereist.
4. **Reproduceerbaar:** versies vastgepind (flake.lock of `versions.env`), `doctor` en `selftest` bewijzen dat de installatie werkt.
5. **Harness-code is voor de agent onschrijfbaar** (Nix-store of `denyWrite`; je doet dit al met `AGENT_DIR`/`HARNESS`).

### 7.2 Nix-pad (Mac mini, personal Mac, home inference server, Ubuntu-box)

Eén flake, vier uitgangen. **Schets, niet getest**:

```nix
# flake.nix (schets)
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    llm-agents.url = "github:numtide/llm-agents.nix";   # pi, sandbox-runtime, docker-sbx; cache.numtide.com
    home-manager.url = "github:nix-community/home-manager";
  };
  outputs = { self, nixpkgs, llm-agents, ... }: let
    systems = [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ];   # home inference server = aarch64-linux
    forAll = f: nixpkgs.lib.genAttrs systems (s: f nixpkgs.legacyPackages.${s} llm-agents.packages.${s});
  in {
    packages = forAll (pkgs: la: {
      # wrapper: zet PI_CODING_AGENT_DIR, HARNESS_DIR (store-pad), PATH met srt/jq/rg/gitleaks/semgrep
      default = pkgs.callPackage ./nix/pi-harness.nix { pi = la.pi; srt = la.sandbox-runtime; };
      doctor  = pkgs.callPackage ./nix/doctor.nix {};
    });
    homeManagerModules.default = import ./nix/hm-module.nix;
    devShells = forAll (pkgs: la: { default = pkgs.mkShell { packages = [ la.pi pkgs.jq pkgs.ripgrep ]; }; });
    checks = forAll (pkgs: _: { selftest = pkgs.runCommand "selftest" {} "bash ${./selftest.sh} && touch $out"; });
  };
}
```

Home-manager-module (opties, schets):

```nix
programs.pi-harness = {
  enable = true;
  profile = "home";                      # of "work"
  sandbox = "sbx";                       # srt | container | sbx | openshell | microvm | none
  models.file = ./models.home.json;      # per profiel
  extraAllowedDomains = [ "api.openai.com" ];
  corporateCA = null;                    # pad naar PEM voor werk
};
```

Wat de module doet:
- Installeert de wrapper `pi-harness` (+ `pi` zelf) en zet per profiel `PI_CODING_AGENT_DIR=~/.pi/profiles/<profile>/agent` en `PI_CODING_AGENT_SESSION_DIR=~/.pi/profiles/<profile>/sessions`.
- Zet `extensions/`, `skills/`, `agents/` als **symlinks naar de Nix-store** (read-only, dus door de agent niet te wijzigen). `settings.json` en `auth.json` blijven schrijfbaar in het profielmap (Pi schrijft er zelf in), met een `activation`-stap die jouw managed keys in `settings.json` merget (zoals je `install.sh` met jq doet).
- Op de home inference server: vLLM/LiteLLM-containers als `systemd`-units (Nix beheert de host; vLLM zelf in container volgens NVIDIA-praktijk). Dit hoort in je bestaande Nix-config, niet in de harness-repo; de harness-repo levert alleen de `models.home.json`.
- Op Mac: `nix-darwin` voor `sbx` via brew-cask/tap (Homebrew in nix-darwin) of `docker-sbx` uit llm-agents.nix.
- **Pi-versie:** pakket komt uit llm-agents.nix (daily updates, aarch64-darwin en aarch64-linux gedekt). Controleer welke Pi-versie het levert; pin via `flake.lock` en bump maandelijks.

Een-commando-installatie:
```
nix run github:<jij>/pi-harness#install -- --profile home --sandbox sbx      # met flake
home-manager switch --flake .#dennis@mac-mini                                  # declaratief
```

Opmerking: **Nix op een werk-Mac** vereist meestal admin (`/nix`-volume, daemon). Zonder admin niet doen; gebruik §7.3.

### 7.3 Niet-Nix-pad (werk-Mac, collega's, snelle try-out)

`install.sh --profile work|home [--sandbox srt|sbx|container] [--prefix ~/.local]`:
1. Preflight: Node ≥ 22.19 (Pi-eis volgens jouw Dockerfile; `NODE_USE_SYSTEM_CA` is daar ook beschikbaar), `git`, `jq`, `rg`. Mist iets: print exact commando (`brew install …`) en stop; installeer niets stilzwijgend.
2. Pi installeren in **gebruikersprefix**: `npm config set prefix ~/.npm-global` of `npm i -g --prefix ~/.local --ignore-scripts @earendil-works/pi-coding-agent@<pin>`. `--ignore-scripts` voorkomt postinstall-code (supply-chain; jouw eigen advies).
3. Werkt Homebrew niet zonder admin: user-prefix-Homebrew (`~/homebrew`, niet officieel ondersteund; sommige bottles werken niet) of releases van `jq`, `ripgrep`, `gitleaks` als losse binaries in `~/.local/bin`. Vraag IT of Homebrew via Self Service/Jamf bestaat; dat is vaak het snelst.
4. Kopieer `agent/` naar `~/.pi/profiles/<profile>/agent` (rsync, `chmod -R a-w` op extensions/skills/agents), schrijf `models.json` uit `models.<profile>.json` en `settings.json` met profielwaarden.
5. Installeer `srt` (npm, pinned) voor sandbox `srt`; voor `sbx`: `brew install docker/tap/sbx` en `sbx login`.
6. Voer `pi-harness doctor` uit en daarna `selftest.sh --quick`.

### 7.4 Container-runtime en licenties (Docker Desktop vermijden op werk)

| Runtime | Kosten/licentie | Admin | Opmerking |
|---|---|---|---|
| Docker Desktop | Betaald voor bedrijven ≥250 medewerkers of >$10M omzet (Docker-voorwaarden); privé/klein gratis | Meestal ja | Op werk **niet zelf installeren**; vraag of het bedrijf al een licentie heeft. |
| Docker Sandboxes `sbx` | CLI gratis; account-login | Nee (Apple Virtualization.framework; niet door mij op MDM getest) | Docs: geen Docker Desktop nodig. MDM kan brew-taps, virtualisatie of onbekende binaries blokkeren. |
| Colima (+ Docker CLI) | Open source | Meestal nee (Lima) | Virtualisatie kan door beleid geblokkeerd zijn. |
| Podman (machine) | Open source | Soms | Compose via `podman compose`; net-/secret-semantiek wijkt iets af: test jouw compose. |
| OrbStack | Gratis voor persoonlijk gebruik; commercieel betaald | Nee | Alleen privé. |
| Apple `container` | Open source | macOS 26+ | Geen compose; egress-sidecar moet je anders opzetten. |

**Beleid in het werkprofiel:** `sandbox = srt` default; container/sbx alleen na expliciete opt-in in `profile.json` én `doctor`-groen. Geen Docker Desktop-afhankelijkheid in scripts (gebruik `docker`/`podman` generiek, detecteer runtime).

### 7.5 macOS zonder admin en zonder Docker: wat werkt

- **`srt` (Seatbelt):** geen admin, geen daemon, geen Docker; beperkt filesystem en dwingt netwerk via een lokale proxy met domeinfilter af (ontwerp volgens de srt-README; ik heb op een beheerde Mac niets getest). Dit is jouw `trust`-extensie sandbox-modus; werkt dus al.
- **Wat je verliest t.o.v. container/microVM:** geen kernelgrens, geen aparte netwerkstack met squid-audit, `pi-lsp` en language servers draaien in het Pi-proces buiten de sandbox. Compenseer met: `unsandboxedCommands` leeg + getypeerde `vcs_*`-tools (P0-4), strakke `allowedDomains` per project, audit-log (§4.10), en alleen **getrouwde** repo's van het bedrijf.
- **Mogelijke MDM/EDR-wrijving:** endpoint-beveiliging kan `sandbox-exec`/nieuwe processen of lokale proxy-poorten markeren. Dit is niet door mij getest; meld het vooraf bij IT (zie §7.8 voor beleidsvragen).
- **Toegestane software:** controleer of open-source AI-agents en npm-packages op de allowlist staan en of code naar externe modelproviders mag (data-classificatie).

### 7.6 Bedrijfsproxy en TLS-inspectie (CA-afhandeling)

Symptoom: `UNABLE_TO_GET_ISSUER_CERT_LOCALLY`, `self-signed certificate in certificate chain`, of Pi/MCP/`npm` kan niet verbinden.

1. **Node (Pi):** 
   - Voorkeur: `NODE_USE_SYSTEM_CA=1` (leest de OS-trust store, waarin MDM meestal de bedrijfs-CA al zet; Node ≥ 22.19 / 24.6, volgens Node-docs).
   - Alternatief: `NODE_EXTRA_CA_CERTS=/pad/corp-root.pem` (voegt toe aan de ingebouwde CA's; bundel met root + intermediate). 
   - Niet doen: `NODE_TLS_REJECT_UNAUTHORIZED=0`.
   - `doctor` test dit met een echte TLS-handshake naar de modelendpoint en laat de uitgever van het certificaat zien.
2. **Andere tools:** `git` (`http.sslCAInfo`), `npm` (`cafile`), `pip` (`PIP_CERT`/`REQUESTS_CA_BUNDLE`), `curl` (`CURL_CA_BUNDLE`), `uv` (`SSL_CERT_FILE`/`--native-tls`), gitleaks/semgrep (eigen certs). Genereer een profielbestand `proxy.env` met al deze variabelen vanuit één `corporateCA`-optie.
3. **Proxy:** `HTTPS_PROXY`/`HTTP_PROXY`/`NO_PROXY` uit het systeem (`scutil --proxy`, PAC-bestand!). Veel bedrijven gebruiken een **PAC**: Node leest die niet; vraag IT om een expliciete proxy-URL of gebruik een lokale PAC-naar-proxy-resolver (hier ontbreekt een geverifieerde aanbeveling).
4. **Binnen de sandbox:** 
   - `srt` + bovenliggende bedrijfsproxy: **onbekend/niet geverifieerd** hoe de srt-proxy naar de upstream-proxy chained. Test in `doctor` en documenteer. Fallback: sandboxprofiel `none` voor de netwerk-afhankelijke tool + domeinfilter via de bedrijfsproxy, of container-profiel met squid `cache_peer` (je hebt `conf.d/upstream.conf.example`).
   - Container: mount de CA read-only (`container/certs/corp.pem`) en zet `NODE_EXTRA_CA_CERTS`; installeer in image via `update-ca-certificates` bij build alleen voor werk-builds.
5. **Pi-modelverkeer** naar Azure/Foundry loopt via TLS-inspectie: de CA moet vertrouwd zijn; test met `curl -v`.
6. **Telemetrie/updates uit:** jouw image zet `PI_OFFLINE=1`; controleer in de werk-installatie dat Pi's update-check en eventuele telemetrie uit staan (verifieer de actuele env-vars in Pi-docs voordat je ze vastlegt).

### 7.7 Entra-ID-vriendelijke modelauth (werk)

Voorkeursvolgorde, van minst naar meest eigenbouw:

| # | Optie | Hoe | Voor/tegen |
|---|---|---|---|
| 1 | **Bedrijfs-gateway** (bijv. Azure API Management/LiteLLM-van-IT) als OpenAI-compatible `baseUrl` + per-gebruiker key of token | `models.work.json` met `baseUrl` en `apiKey: "!security find-generic-password -s pi-work-gateway -w"` | Simpelst; IT regelt Entra/Conditional Access, logging, DLP. Vraag IT of dit bestaat. |
| 2 | **Pi's `azure`-provider met API-key** | `AZURE_OPENAI_API_KEY`, `AZURE_OPENAI_BASE_URL` (of resource-name), deployment-map | Eenvoudig, maar veel organisaties zetten `disableLocalAuth` (keys uit) of rouleren; dan niet beschikbaar. |
| 3 | **Entra-token via `az`** | `apiKey: "!az account get-access-token --resource https://cognitiveservices.azure.com --query accessToken -o tsv"` (scope `https://cognitiveservices.azure.com/.default`) | Geen key op schijf; werkt met SSO (`az login`). **Te testen:** of Pi het `!`-commando per request of gecached uitvoert (tokens leven ~1 uur). Rol nodig: *Cognitive Services OpenAI User* op de resource (Microsoft Learn). |
| 4 | **Community-extensie `pi-foundry-auth` / `pi-azure-foundry`** | `@azure/identity` `DefaultAzureCredential` (az-login, device code, managed identity); `pi-azure-foundry` ontdekt deployments en routeert Anthropic-deployments naar het Anthropic-endpoint | Mooiste UX, maar third-party code in je vertrouwensgrens: lees broncode, pin, geen auto-update, laat IT/security het weten. |
| 5 | **Lokale gateway-sidecar met Entra** (LiteLLM naast Pi) | LiteLLM haalt Entra-tokens (service principal of device-login) en geeft Pi een lokale endpoint | Past bij jouw container-profiel; geen token in agent. Controleer de actuele LiteLLM-docs voor Azure-AD-opties voor je het kiest. |

Aandachtspunten:
- **Conditional Access/device compliance:** `az login` kan een compliant device vereisen; in de beheerde Mac werkt SSO meestal, op je privé-Mac niet. Gebruik dus **nooit** het werk-model vanaf privé-machines.
- **Welke modellen:** Foundry levert o.a. OpenAI-modellen (Responses API) en Anthropic-modellen; kijk welke deployments IT heeft goedgekeurd en zet `contextWindow`/`maxTokens` expliciet per deployment.
- **Data:** controleer voorwaarden (geen training, regio, retentie) en of code-inhoud mag naar het model; leg dat vast in `profile.json` als `dataClassification`.
- **Geen tokens in de agent:** in container/sbx via gateway; bij `srt` staat het token alleen in het Pi-proces (host), niet in de bash-env (haal het commando uit de bash-env door `apiKey` via Pi's eigen provider-laag te resolven; je guard blokkeert al env-dumps, test dat).

### 7.8 Werkprofiel: concrete verschillen

`profiles/work/profile.json` (schets):
```json
{
  "name": "work",
  "sandbox": "srt",
  "models": "models.work.json",
  "localModels": false,
  "allowedDomains": ["<azure-endpoint>.openai.azure.com", "<corp-git-host>", "<corp-registry>"],
  "allowedRemotes": ["git@<corp-git-host>:*", "https://<corp-git-host>/*"],
  "deniedRemotes": ["github.com/DennisvDijk/*"],
  "unsandboxedCommands": [],
  "vcsTools": { "push": "branch-prefix:agent/", "mergeRequest": true },
  "gateWaiver": "off",
  "proxy": { "useSystemCA": true, "extraCA": null },
  "telemetry": "off",
  "memory": { "shared": false, "embeddings": "none" }
}
```
Verschillen t.o.v. `home`: geen home inference server/LiteLLM-lokale endpoints, geen NAS-mounts, geen embeddings-model lokaal (FTS5-only), geen cloud-sandbox, kleinere allowlist, `deniedRemotes` zodat privé-repo's niet vanuit werkprofiel bereikbaar zijn, en alle vrije-tekst-memory blijft op de werk-Mac (niet naar privé-NAS synchen).

Beleidsvragen om vooraf met IT/security af te stemmen (reversibel, jij beslist wie je benadert): mag een open-source agent-CLI op de werk-Mac? Welke modelendpoints zijn goedgekeurd? Is er een bestaande gateway? Mag `sandbox-exec`/lokale proxy? Wie reviewt community-extensies? Mag code-context naar het model (classificatie)?

### 7.9 Werk en privé gescheiden houden

1. **Fysiek:** werkprofiel alleen op de werk-Mac; privéprofiel nooit op werk-Mac (Entra/MDM-eigendom; ook juridisch schoon).
2. **Config:** aparte `PI_CODING_AGENT_DIR` en `PI_CODING_AGENT_SESSION_DIR` per profiel; **nooit** `~/.pi/agent` delen of mounten tussen profielen (je container mount nu `~/.pi/agent`-achtige paden: per profiel een eigen map).
3. **Secrets:** aparte Keychain-service-namen (`pi-work-*`, `pi-home-*`) of aparte keychains; Linux: `sops-nix`/`agenix` per host; nooit secrets in repo of Nix-store.
4. **Repo-grens:** `project_trust`-hook + `allowedRemotes/deniedRemotes` in `profile.json`: de extensie weigert te starten (of trust) als `git remote get-url origin` niet bij het profiel past. Goedkoop en hard.
5. **Kennis/memory:** per profiel eigen `memory/` en `kb/`; uitwisseling alleen via een bewuste export (bijv. generieke skills in git; geen bedrijfsdata).
6. **Netwerk:** profiel-specifieke allowlists; de privé-allowlist bevat nooit bedrijfsdomeinen en omgekeerd.
7. **Shell/direnv:** `direnv` `.envrc` per werkmap zet `PI_PROFILE`; prompt toont profiel (kleur) om vergissingen te voorkomen.
8. **Updates:** gedeelde harness-code komt uit dezelfde repo, maar het werkprofiel pint een **eigen** versie; wijzigingen eerst op privé testen, dan taggen.

### 7.10 `pi-harness doctor`

Controleert in <10 s en print groen/rood met een fix-hint: Pi-versie vs pin; Node-versie; sandboxbackend aanwezig én effectief (probeer een schrijfpoging buiten de repo en een verbinding naar een niet-toegestaan domein: moet falen); userns-/AppArmor-status op Linux; CA/proxy-handshake naar het modelendpoint; modelreachability (`pi mcp list` en een 1-token completion); gitleaks/semgrep aanwezig en gepind; profiel vs `git remote`; harness-bestanden onschrijfbaar voor de agent; geen secrets in env van bash-tool; squid/gateway bereikbaar (container); aantal pending waivers. `doctor --json` voor CI.

---

## 8. Geprioriteerde verbeterlijst

**P0: nu doen (klein, hoge waarde of waarheid)**
- **P0-0** README corrigeren (§2.1): leaderboard-claim, bronnen, datum/versie; Pi → 1.8.0 bump + selftest; vergrendel versies.
- **P0-1** Gate-waiver uitzetten in onbeheerde/container-modus (`PI_GATE_WAIVER=off`); in beheerde modus alleen met menselijke bevestiging.
- **P0-2** **Attestatie:** de host-extensie schrijft `attest/<sha>.json` (commit, gate-uitkomsten + log-hashes, reviewer-verdicts met bewijs, hash van `agent/`+`core/`+`sandbox.json`, Pi-versie, model-ID's) en ondertekent (SSH-signing `ssh-keygen -Y sign`, of sigstore/cosign voor team). Plaats buiten agent-schrijfbereik en verhuis gate-state weg uit `.git`. CI verifieert handtekening en draait gates opnieuw. Dit maakt "merge-ready" bewijsbaar i.p.v. beweerd.
- **P0-3** Container: geen key meer voor de agent (LiteLLM-sidecar, key server-zijdig of kortlevend per run); test squid op IP-literal/CONNECT-misbruik; versmal allowlist.
- **P0-4** Getypeerde host-tools `vcs_fetch/push/mr_open/clone` i.p.v. `unsandboxedCommands`; verwijder die regex-uitzonderingen.
- **P0-5** Delegate-kind: omgeving schoonmaken (alleen `PATH`, `HOME`, profielvars, modelcredentials via provider), `--no-extensions -e trust`.

**P1: installatie en werkprofiel (jouw extra eis)**
- **P1-1** Repo-structuur voor profielen (`profiles/home`, `profiles/work`), `profile.json`-schema en validatie.
- **P1-2** Nix-flake + home-manager-module + wrapper (§7.2); `checks.selftest`.
- **P1-3** `install.sh --profile` voor niet-Nix (§7.3) en `pi-harness doctor` (§7.10).
- **P1-4** Sandbox-backend-schakelaar (`PI_SANDBOX`) met adapters: `srt`, `container`, `sbx` (`--clone`, officiële `pi-kit` als basis), `openshell`.
- **P1-5** Werkprofiel: `models.work.json` (gateway/`azure`/Entra-opties), CA/proxy-bestand, remote-allowlist via `project_trust`, geen lokale modellen.
- **P1-6** Post-edit syntax/typecheck; diff-mutation testing in `full`; test-oppression-regels.

**P2: kwaliteit en inzicht**
- **P2-1** `evals/` (seeded bugs, guard-bypass-corpus, eigen taken; 3 pogingen; pass^3, kosten); draai bij Pi-bump/modelwissel/prompt-wijziging.
- **P2-2** Audit-JSONL + optionele OTLP; `pi.appendUsage`; LiteLLM-budgetten per run.
- **P2-3** Reviewer `context: diff-only`, JSON-verdicts, kalibratie met seeded bugs.
- **P2-4** Twee-fasen-netwerk (install vs werk); L7-regels waar OpenShell wordt gebruikt.
- **P2-5** Automatische context-reset + gestructureerde compactie; evalueer effect.
- **P2-6** gVisor-runtimeoptie in compose; `sbx --clone` voor parallelle taken.
- **P2-7** Zoeken: qmd/sqlite-vec optioneel; alleen op privé-profiel.

**P3: verkennen**
- microvm.nix-agentvm op Ubuntu/home inference server; Apple `container` op macOS 26; Magpie-bouwstenen lezen (`egress-gateway`, `container-gateway`); oppi-tooldesign (300 s shell-timeout, begin+einde-truncatie, edit toont gewijzigde regels) in een eigen tool-extensie; Gondolin; OpenShell Cedar-migratie volgen; lokaal classifier-model als extra laag.

---

## 9. Voorgestelde repo-indeling (naast je bestaande bundel)

```
pi-harness/
├── flake.nix  flake.lock
├── nix/                 # pi-harness.nix, hm-module.nix, doctor.nix, checks
├── install.sh           # niet-Nix, --profile, --sandbox
├── bin/pi-harness       # wrapper: profiel kiezen, env zetten, doctor, run-in-sandbox
├── profiles/
│   ├── home/  profile.json  models.json  allowlist.txt
│   └── work/  profile.json  models.json  allowlist.txt  proxy.env.example
├── agent/               # bestaand: extensions, skills, agents, settings (read-only uitgerold)
├── core/                # bestaand + attest.sh, mutation.sh
├── sandbox/             # backends: srt/ container/ sbx/ openshell/  (gelijk interface)
├── workspace-template/  # bestaand
├── evals/               # seeded-bugs/, guard-bypass/, tasks/, run.sh
├── docs/                # RESEARCH.md-afgeleiden, decision records
└── test/                # bestaand + doctor/proxy/CA-tests
```

---

## 10. Beslissingen voor jou

1. **Attestatie-sleutelbeheer:** SSH-signing met een sleutel op de host (eenvoudig, persoonlijk) of sigstore/cosign (team-waardig, extra infra)? Aanbeveling: SSH-signing nu, cosign alleen bij teamgebruik.
2. **Werk-sandbox:** alleen `srt` accepteren (minder isolatie, geen IT-wrijving) of `sbx`/Colima-VM aanvragen bij IT (meer isolatie, mogelijk geweigerd, Docker-account)? Aanbeveling: start met `srt` + getypeerde vcs-tools + strikte allowlist; vraag parallel naar een VM-optie.
3. **Modelauth werk:** bedrijfs-gateway (optie 1) als IT dat heeft; anders optie 3 (`az`-token) voordat je third-party-extensies introduceert. Beslis na een 30-minuten-test met `az` en jouw tenant.
4. **Mate van eigen bouw:** wil je de officiële Pi-kits (`pi-kit` voor sbx, `--from pi` voor OpenShell) als basis (minder onderhoud) of je eigen profielen houden (meer controle)? Aanbeveling: officiële kit als basis, eigen policy-laag erboven.

---

## 11. Bronnen (met datum; P = primair, S = secundair)

**Pi en harnesses**
- P: Pi docs, extensions/security/codemode/containerization/providers: https://pi.dev/docs/latest/ (geraadpleegd 6 dec 2026); pakketten: https://pi.dev/packages
- P: Pi 1.8.0 release (3 dec 2026): https://github.com/earendil-works/pi/releases
- P: Harness Leaderboard (HF Space, Joël Niklaus; live API v0.1.16, 6 dec 2026): https://huggingface.co/spaces/harness-hub/harness-leaderboard (JSON: https://harness-hub-harness-leaderboard.hf.space/api/index); lokale kopie: `/workspace/pi-harness-research/index.json`
- S: dev.to-samenvatting v0.1.9 (20 nov 2026); LinkedIn-post Niklaus (5 nov 2026) met 11,7×-claim en reacties.
- S: FreeHand (Microsoft Research, arXiv 2612.02442, 1 dec 2026) via agentconn-samenvatting (5 dec 2026).
- P (Anthropic): *The new rules of context engineering for Claude 5 generation models* (Thariq Shihipar, 24 jul 2026): https://claude.com/blog/the-new-rules-of-context-engineering-for-claude-5-generation-models
- P: *Agent harness design: 3 patterns…* (Lance Martin): https://claude.com/resources/articles/harnessing-claudes-intelligence
- P: *Harness design for long-running application development* (Anthropic Engineering, 24 mrt 2026).
- P: Claude Code auto mode (Anthropic Engineering; FPR 0,4%, FNR 17%): https://www.anthropic.com/engineering
- P: Claude Code best practices: https://code.claude.com/docs/en/best-practices

**Sandboxing en isolatie**
- P: Docker Sandboxes docs (isolation/security, `sbx`): https://docs.docker.com/ai/sandboxes/
- P: NVIDIA OpenShell (CNCF Sandbox 9 nov 2026): https://nvidia.github.io/OpenShell-Research
- P: Anthropic sandbox-runtime: https://github.com/anthropic-experimental/sandbox-runtime
- P: Apache Magpie: https://magpie.apache.org/docs
- P: numtide/llm-agents.nix: https://github.com/numtide/llm-agents.nix
- S: Pillar Security/OpenCode RCE (Infosecurity Magazine, 20 okt 2026).

**Install/werk**
- P: Node.js CLI-docs (`NODE_USE_SYSTEM_CA`, `NODE_EXTRA_CA_CERTS`): https://nodejs.org/api/cli.html
- P: Microsoft Learn: Azure OpenAI Entra-ID-auth en rol *Cognitive Services OpenAI User*.
- P: Docker-prijzen/voorwaarden (Docker Desktop ≥250 medewerkers of >$10M).
- S/community: `pi-foundry-auth`, `pi-azure-foundry` (pi.dev/packages en GitHub).

**Lokale modellen (derde partij, onbewezen cijfers)**
- S: gpuwerk (okt 2026), patriotconsulting (sep 2026), NVIDIA-forums over local hardware/home inference server.

**Beperkingen van dit onderzoek**
- Ontwerpdocument niet gelezen (privébestand, tool weigerde).
- Bundel statisch gereviewd, niet gedraaid. F4-F8 zijn hypothesen die een test nodig hebben.
- Niet geverifieerd: Pi-versie in llm-agents.nix; Pi's `!command`-token-caching; srt + upstream proxy/TLS-inspectie; sbx op Linux en MDM-Macs; Ubuntu 24.04 userns/bwrap; squid `dstdomain` met IP-literals; LiteLLM Entra-opties; oppi-details; FreeHand-paper zelf.
