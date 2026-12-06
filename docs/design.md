> **Superseded claims.** This is the original Dutch design, kept for context.
> The Harness Leaderboard paragraph (shared #1, OpenCode ~11× more expensive) was wrong by 6 December 2026.
> The English README and docs/verification.md have the numbers that were checked.
> Work does not use this file's LiteLLM-at-home layout: work is company LiteLLM only, personal is home inference server and direct APIs.
> The work shed is the work Mac (Colima or Seatbelt), not a cloud VM.

# Pi trust harness — open-source configuratie die je 1-op-1 uitrolt

Doel: werk dat je kunt mergen zonder de diff zelf te lezen. Elke "klaar" is onderbouwd met
bewijs, deterministisch afgedwongen en gecontroleerd door reviewers die niet weten hoe de
code tot stand kwam. Alles open source: Pi (MIT), deze bundel, en de sandbox-runtime (Apache-2.0).

---

## TL;DR

- **Harness: Pi.** MIT-licentie, gedeelde koploper op de onafhankelijke Harness Leaderboard
  tegen de laagste kosten per opgeloste taak, een minimale systeemprompt en een extensie-API
  waarmee je tool calls kunt blokkeren en de agent kunt terugsturen. Je gebruikt het al.
- **Wat Pi mist, levert deze bundel:** sandbox, subagents, quality gates en guardrails in
  **één eigen extensie** (`trust`). Daarnaast vijf first-party Pi-extensies (meegeleverd
  en vastgepind), Pi's ingebouwde `codemode` en precies één community-package (`pi-lsp`,
  vastgepind). Zie §4 voor wat er bewust níét in zit.
- **"Klaar" wordt door de harness bepaald, niet door het model:** de run mag niet eindigen
  zolang de gates rood zijn.
- **Onafhankelijke controle:** de `merge-ready` skill laat read-only reviewers met een schone
  context de change beoordelen, laat een adversary in een wegwerp-worktree tests schrijven om
  hem te breken, en laat elke bevinding weerleggen voordat hij telt.
- **Filesystem-first workspace (§9):** een aparte Git-repo waarin het filesystem het geheugen is
  (`knowledge/`, `memory/`, `tasks/`, `artifacts/`), skills de procedures zijn en kleine CLI's in
  `tools/` het werk reproduceerbaar maken. Skills, tools en het operating contract zijn voor de
  agent onschrijfbaar; nieuwe skills gaan via `skills-proposed/` en jouw review.
- **Zoeken in drie fases (§9.5):** ripgrep, SQLite FTS5 met ranking, en hybride met embeddings
  van je eigen gateway of home inference server. Het filesystem blijft de bron; de index is afgeleid.
- **Container-profiel (§9.6), gebouwd en getest:** Pi als geheel geïsoleerd, skills en tools
  read-only, LiteLLM-key als secret-bestand, en **afgedwongen egress**: Pi zit op een netwerk
  zonder route naar buiten; alleen een squid-proxy met allowlist komt eruit. Profielen voor
  NVIDIA OpenShell en Docker Sandboxes erbij.
- **Getest:** 89 checks op de policy-scripts, 52 end-to-end checks in een echte Pi 1.7-runtime
  (gescript nepmodel, echte sandbox, de complete extensie-stack en alle skills samen), 45 op de
  workspace-tools, 24 op de container-configuratie en 19 tegen de draaiende images (waaronder
  een echte Pi-modelcall door de egress-proxy). Draai ze zelf na elke `pi update`.
- **Eerlijk:** 100% garantie bestaat niet. Je krijgt MERGE-READY met bewijs. Merge, deploy en
  promotie blijven een menselijke of pipeline-stap.

---

## 1. Welke open-source harness, en waarom

| Harness | Licentie | Oordeel | Waarom |
|---|---|---|---|
| **Pi** | MIT | **Keuze** | Gedeeld #1 op de Harness Leaderboard (zelfde model, zelfde instellingen) en de goedkoopste van de koplopers. De minimale prompt is precies wat Anthropic's context-engineering-advies vraagt. De extensie-API kan tool calls blokkeren en een run laten doorgaan (`agent_before_settle`). Ondersteunt AGENTS.md en de Agent Skills-standaard, en is via ACP-adapters aan te sluiten op je ACP-bridge. Zit al in je cmux/herdr/worktrunk-flow. |
| **Codex CLI** | Apache-2.0 | Plan B | Ingebouwde OS-sandbox, hooks met bijna dezelfde semantiek als Claude Code, en subagents. Maar met dezelfde open modellen scoort hij lager, sterk wisselend per model, en OpenAI bepaalt de koers. De scripts in `core/` werken ongewijzigd als Codex-hooks (zelfde JSON-contract). |
| **Kimi Code** | MIT | Afgevallen | Hooks, subagents, ACP en technisch sterk (gebouwd op pi-tui). Maar Moonshot bepaalt de koers en de defaults: een leveranciersrisico voor een NIS2-organisatie. |
| **Hermes Agent** | MIT | Afgevallen | Ook gedeeld #1, maar het is een persoonlijke agent met een messaging-gateway, cron en zelf-aanpassende skills. Groot aanvalsoppervlak voor coding-werk. |
| **OpenCode** | MIT | Afgevallen | Laag op de leaderboard en ongeveer 11× duurder per opgeloste taak dan Pi. Daarnaast de Console-breach en een stil gepatchte RCE in 2026. |
| **Goose, OpenHands, Qwen Code** | Apache/MIT | Afgevallen | Niet in de koplopersgroep, of meer platform dan harness. |

**De les uit de benchmarks:** met hetzelfde model liggen de beste harnesses binnen de ruis van
elkaar. Kwaliteit komt uit wat je *afdwingt* (verificatie, onafhankelijke review, grenzen).
Daarom is Pi de basis: de kleinste kern waar je dat zelf controleerbaar bovenop zet.

---

## 2. Het vertrouwensmodel: 5 lagen

```
1. SPEC     /skill:spec         → SPEC.md met toetsbare acceptatiecriteria (wat is "klaar")
2. BOUWEN   pi (main)           → thinking high, test-first, sandboxed shell, guardrails
3. GATES    agent_before_settle → lint/typecheck/tests; rood = de run gaat verder   (deterministisch)
4. REVIEW   /skill:merge-ready  → full gates + secrets + SAST + diff-smells, dan via `delegate`:
                                  spec-verifier · security-reviewer · code-reviewer · test-adversary
                                  daarna weerlegt een verse reviewer elke bevinding  (onafhankelijk)
5. MENS     MR + CI             → jij of CI merget, GitOps deployt, Kargo-promotie door een mens
```

| Laag | Vangt | Mist |
|---|---|---|
| Spec | Verkeerd begrepen opdracht, te kleine scope | Implementatiefouten |
| Gates | Kapotte tests, types, lint, formatting | Tests die het verkeerde testen |
| Diff-smells | `.only`, `--no-verify`, geskipte tests, onderdrukte lint, aangepaste gates | Subtiele logica |
| Reviewers + adversary | Logica, security, ontbrekende criteria, tests die niets bewijzen | Wat niet lokaal te testen is |
| Mens + CI | Productiecontext, timing, business-risico | – |

---

## 3. Wat er in de bundel zit

### `~/.pi/agent/extensions/trust/` — één extensie, zeven taken

| Onderdeel | Pi-event | Wat het doet |
|---|---|---|
| guard | `tool_call` (bash) | Roept `core/guard-bash.sh` aan en blokkeert ~35 "nooit"-acties: force-push, push naar protected branches, `--no-verify`, merge, publish, `kubectl/helm/terraform apply`, `curl \| sh`, secrets lezen, eigen guardrails aanpassen, muterende `glab`/`gh`-calls (approve, CI triggeren, API-POST/PUT/DELETE, tokens tonen), en git/gh/glab-opties die buiten de sandbox een programma starten (`--template`, `-c`, `--upload-pack`, extensies, aliassen, `core.hooksPath`). Crasht het script, dan blokkeert de extensie (fail closed). `git push` vraagt altijd om bevestiging. |
| sandbox | `tool_call` (bash) | Elk shellcommando draait in `srt` (Seatbelt op macOS, bubblewrap op Linux). Schrijven mag alleen in de repo, temp en package-caches. Netwerk alleen naar de allowlist. `~/.ssh`, `~/.aws`, `auth.json` e.d. zijn onleesbaar. Zonder `srt` is de shell geblokkeerd. |
| paden | `tool_call` (read/write/edit/grep/find/ls) | Secrets zijn onleesbaar, ook via een symlink in de repo. De eigen config (`settings.json`, `models.json`, extensies, agents, skills, harness) en `.git/hooks`/`.git/config` zijn onschrijfbaar. Gates, CI-bestanden en de `protectedPaths` uit `.pi/trust.json` alleen met jouw bevestiging. |
| post-edit | `tool_result` | Formatter van het project en een secret-scan van het geschreven bestand. Een gevonden key gaat direct terug naar het model. |
| gate | `agent_before_settle` | Draait `quality-gate.sh` **in dezelfde sandbox** (tests zijn projectcode). Bij rood krijgt het model de faaloutput en gaat de run door. Na 5 pogingen meldt hij luid dat het werk NIET klaar is. Zonder `srt` draait de gate niet en meldt hij "NOT verified". |
| delegate | eigen tool | Subagents als losse `pi -p`-processen met een verse context, eigen prompt en beperkte tools. Reviewers zijn read-only (tools + `readonly-bash.sh`); de adversary werkt in een wegwerp-worktree en levert een patch terug. Max 6 parallel en niet genest. |
| context | `session_start` | Geeft verwijzingen naar SPEC, progress-notes, de workspace-indexen en actieve taken, plus de baseline voor de gate. |

Commando's: `/gates [fast|full]`, `/trust` (toont wat er afgedwongen wordt).

### Overige bestanden

| Bestand | Wat | Waarom |
|---|---|---|
| `~/.pi/agent/AGENTS.md` | 48 regels werkafspraken | Kort en op oordeel gebaseerd: Anthropic haalde >80% van de Claude Code-systeemprompt weg zonder kwaliteitsverlies, en hetzelfde principe geldt hier. |
| `~/.pi/agent/agents/*.md` | spec-verifier, security-reviewer, code-reviewer (lenzen + weerleggen), test-adversary | Een losse, sceptische evaluator, omdat agents hun eigen werk te positief beoordelen. |
| `~/.pi/agent/skills/` | `spec`, `merge-ready`, `handoff`, plus de domeinskills `software-engineering`, `security-review`, `architecture`, `infrastructure`, `deep-research` (met templates en scripts) | Procedures laden pas als ze nodig zijn (progressive disclosure), en werken ook in andere harnesses. Waarom globaal: zie §9.3. |
| `~/.pi/agent/settings.json` | thinking `high`, project trust `ask`, extra tools (`grep`, `find`, `ls`, `codemode`), vastgepind `pi-lsp` | Wordt gemerged met je bestaande settings. |
| `~/.pi/agent/models.example.json` | LiteLLM (Claude via `anthropic-messages`, GPT via `openai-responses`) en home inference server (Qwen-tiers via vLLM) | Je bestaande `models.json` blijft onaangeroerd. |
| `~/.pi/harness/core/*.sh` | De policy zelf: guard, readonly, gates, diff-smells, post-edit, settle-gate, context | Shell, testbaar, harness-onafhankelijk. |
| `~/.pi/harness/sandbox.json` | Domein-allowlist, uitgezonderde commando's (`git push/fetch/clone`, `glab`, `gh`), schrijfbare caches | Jouw lijst; een herinstallatie overschrijft hem niet. |
| `~/.pi/harness/test/e2e.mjs` | End-to-end test in een echte Pi-runtime met een nepmodel | Vangt API-wijzigingen na `pi update`. |
| `~/.pi/harness/test/{workspace.sh,container.sh,container-runtime.sh,stack.mjs}` | Acceptatietests voor de workspace-tools, het container-profiel (configuratie en draaiende images) en de complete stack incl. skills | Draaien mee in `selftest.sh`. |
| `~/.pi/harness/workspace-template/` | De filesystem-first workspace (§9) | `./install.sh --workspace DIR` |
| `~/.pi/harness/container/` | `Dockerfile`, `compose.yaml`, `entrypoint.sh`, `egress/` (squid + allowlist), `models.container.json`, `models.env.json`, `openshell/`, `sbx/` | Pi als geheel geïsoleerd, egress afgedwongen (§9.6). |
| Project: `AGENTS.md`, `.pi/gates.sh`, `.pi/trust.json` | Projectinstructies, **de definitie van klaar voor deze repo**, repo-domeinen (je GitLab) en `protectedPaths` | Committen. |

---

## 4. Extensies: wat we gebruiken en wat bewust niet

Criteria: open source (OSI), klein genoeg om te lezen, geen downloads of netwerkverkeer tijdens
runtime, geen state buiten je repo of `~/.pi`, en geen overlap met `trust`. Alles hieronder is
samen geladen en getest (`test/stack.mjs`).

### Wel

| Extensie | Bron | Wat het oplevert | Let op |
|---|---|---|---|
| `trust` | Eigen | Guard, sandbox, padregels, post-edit, settle-gate, `delegate`, context | De kern van deze config |
| `codemode` | Pi built-in (via `defaultTools`) | Het model schrijft een script dat tools aanroept, en alleen de output komt in de context. Dat is Anthropic's "laat het model zijn eigen tool-orkestratie doen", en het spaart context bij grote zoek- en testoutput. | Scripts draaien in een QuickJS-sandbox zonder fs of netwerk. Tool calls vanuit scripts gaan óók door de guard (getest). |
| `grep`, `find`, `ls` | Pi built-in tools (staan standaard uit) | Gestructureerde, afgekapte zoekresultaten in plaats van ruwe bash-output | `.env` en andere secrets zijn ook hier geblokkeerd |
| `plan-mode` | First-party voorbeeld, meegeleverd | `/plan` (of Ctrl+Alt+P): read-only verkennen, een genummerd plan, daarna uitvoeren met voortgang via `[DONE:n]` | Interactief; voor onbeheerde runs gebruik je `/skill:spec` |
| `todo` | First-party, meegeleverd | Een `todo`-tool waarmee het model lange taken bijhoudt, ook na compaction. Overzicht via `/tasks`. | Commando hernoemd van `/todos`, want plan-mode gebruikt die naam al |
| `questionnaire` | First-party, meegeleverd | Gestructureerde meerkeuzevragen in tabbladen; de `spec`-skill gebruikt dit voor het interview | Alleen met UI |
| `git-checkpoint` | First-party, meegeleverd | Een `git stash create` per beurt; bij `/fork` kun je de code terugzetten | Untracked bestanden zitten niet in een stash |
| `notify` | First-party, meegeleverd | Melding als Pi klaar is (OSC 777, werkt in cmux/Ghostty) | – |
| `@narumitw/pi-lsp@0.49.13` | Community, MIT | `lsp_diagnostics` en `lsp_fix` op aanvraag. Servers komen van je PATH en draaien alleen tijdens een tool call. | 1 dependency, downloadt niets. Installeer de servers zelf (zie §5). |
| MCP | Pi built-in (`pi mcp`) | MCP-servers, bijvoorbeeld via je LiteLLM-gateway | Geen adapter-package nodig |

De first-party extensies staan als bestanden in `~/.pi/agent/extensions/`, met bovenaan de
Pi-versie waar ze vandaan komen. Ze veranderen dus niet ongemerkt mee met een `pi update`.
Lees ze na een upgrade door.

### Bewust niet

| Package | Waarom niet |
|---|---|
| `pi-subagents`, `@tintinweb/pi-subagents` | `delegate` doet dit, met read-only reviewers en worktree-isolatie. In een test schreef tintinweb child-sessies weg ondanks `--no-session`. |
| `pi-lens`, `@xynogen/pix-diagnostics` | Ze downloaden tijdens runtime binaries van GitHub Releases (pix: "latest"). Dat is een supply-chain-risico; `pi-lsp` doet hetzelfde zonder downloads. |
| `context-mode` | Elastic-2.0: source-available, geen OSI-open-source. Houdt daarnaast een eigen database bij. |
| `pi-web-access` | Zonder eigen keys gaan zoekvragen naar Exa: data verlaat je omgeving, en het is een prompt-injection-kanaal. Thuis kan het eventueel met een eigen SearXNG. |
| `pi-mcp-adapter` | Overschrijft je settings en zet de ingebouwde MCP uit |
| `pi-permission-system`, `cc-safety-net` | Overlapt met de `trust`-guard. permission-system blokkeerde zonder configuratie elk bash-commando. |
| `plannotator`, `rpiv-ask-user-question` | Doen niets zonder UI, dus nutteloos in onbeheerde runs |
| `custom-footer` | Vervangt de footer waarin de `trust`-status staat. Pi's eigen footer toont tokens en context al. |
| `gondolin` | Optioneel als je de tools in een QEMU-microVM wilt. Niet standaard aan, omdat de container- of Coder-route sterker is. |

Een package toevoegen? Altijd met een exacte versie (`npm:pkg@x.y.z`, dan update Pi hem niet
automatisch), na het lezen van de source. Draai daarna `node ~/.pi/harness/test/stack.mjs`.

---

## 5. Installeren

```bash
brew install git jq node ripgrep gitleaks semgrep shellcheck
# language servers voor pi-lsp, alleen wat je gebruikt:
brew install pyright gopls terraform-ls && npm i -g typescript-language-server typescript
npm i -g --ignore-scripts @earendil-works/pi-coding-agent @anthropic-ai/sandbox-runtime
tar xzf pi-harness.tgz && cd pi-harness
./install.sh --dry-run
./install.sh                         # backup in ~/.pi/backup-harness-<tijd>/
bash ~/.pi/harness/selftest.sh       # policy, e2e in Pi (incl. echte sandbox), stack + skills, workspace, container
cp ~/.pi/agent/models.example.json ~/.pi/agent/models.json   # vul de REPLACE-waarden in
pi                                   # dan /trust: sandbox on, gate on, 4 agents; /lsp toont de servers
./install.sh --project ~/code/<repo> # per repository; vul AGENTS.md en .pi/gates.sh in
./install.sh --workspace ~/pi-workspace   # filesystem-first workspace (§9); bestaande bestanden blijven staan
```

Keur bij de eerste start in een repo **project trust** goed, anders worden `.pi/trust.json` en
project-agents genegeerd. Je LiteLLM-key zet je in de Keychain:
`security add-generic-password -s litellm-virtual-key -a "$USER" -w`

---

## 6. Dagelijks gebruik

**Kleine fix**
> "Login faalt na een sessietimeout. Kijk naar token refresh in `src/auth/`, schrijf eerst een
> falende test, fix dan."

De gate laat de run pas eindigen als alles groen is.

**Feature**
1. `/skill:spec rate limiting op de publieke API` → vragen beantwoorden → criteria goedkeuren
2. `/new`, dan: "implementeer SPEC.md"
3. `/skill:merge-ready` → rapport in `.pi/evidence/<branch>.md` → plak het in de MR

**Verkennen eerst:** `/plan` (Ctrl+Alt+P) voor read-only analyse met een stappenplan, en dan
"Execute the plan". Voortgang zie je in de widget; `/tasks` toont de takenlijst van het model.

**Iets terugdraaien:** `/fork` op een eerder punt in de sessie biedt aan de code terug te zetten
(git-checkpoint). Voor grote stappen blijft een commit je beste checkpoint.

**Parallel:** één worktree per taak met worktrunk (`wt`) of herdr, en Pi per pane in cmux.
Elke Pi-instantie heeft zijn eigen sandbox en gate.

**Onbeheerd:**
```bash
pi -p "Implementeer SPEC.md volledig en draai daarna de merge-ready skill. Stop bij MERGE-READY of na drie verificatierondes."
```
Push is zonder UI geblokkeerd. Zet `PI_TRUST_ALLOW_PUSH=1` alleen als de run een feature-branch
mag pushen. Lees 's ochtends eerst het evidence-rapport en niet de diff.

**Modelkeuze voor reviewers (aanrader):** zet in een agent `model: litellm-openai/<gpt-alias>`
als de bouwer Claude is, of andersom. Een reviewer van een andere modelfamilie heeft minder
dezelfde blinde vlekken. Thinking staat per agent op `high`.

---

## 7. Enexis-context

- **Dit lost de blokkade van je ACP-bridge op.** Daar stond: "Pi volgt zodra sandboxing
  opgelost is". Lokaal: `srt` per shellcommando. In Coder: Pi draait als geheel in de
  Nitro-microVM-workspace en `srt` is de tweede laag erbinnen. ACP-adapters voor Pi bestaan
  (`pi-acp`, ook in de Zed ACP-registry); review die zoals elk extern pakket.
- **Gateway:** `anthropic-messages` via LiteLLM houdt prompt caching intact (relevant gezien
  je lage cache-hitrate). Check de base-URL met één testcall; LiteLLM-paden verschillen per versie.
- **WAF:** de AWS-managed regel `CrossSiteScripting_Body` blokkeert prompts met XML/code op
  `/v1/messages`. Sluit body-inspectie voor dat pad uit, net als voor je upload-endpoints.
- **Voor het pilot-team:** `core/` + de extensie zijn een kandidaat voor de "metaharness".
  Policy staat in scripts (reviewbaar, testbaar) en wordt gedistribueerd via
  `enexis/ai-developer-config`. De gates draaien identiek in CI (zie §10).

---

## 8. Hoe veilig, en hoe goed? Eerlijk

### Veiligheid: wat hard afgedwongen is (en getest)
| Dreiging | Maatregel | Hard of zacht |
|---|---|---|
| Destructieve of onomkeerbare acties (force-push, merge, apply, publish, CI triggeren) | Guard, fail closed; push alleen na bevestiging | Hard, maar tekst-matching |
| Agent schrijft buiten de repo, of in zijn eigen config of gates | Sandbox (OS-niveau) + padregels (ook via symlinks) | Hard |
| Secrets lezen (`.env`, `~/.ssh`, `auth.json`, keys) | Padregels voor tools + `denyRead` in de sandbox + guard | Hard voor bestanden |
| Data weglekken via het netwerk | Domein-allowlist in de sandbox | Hard voor shell en tests |
| Door de agent geschreven tests of formatter-plugins die iets kwaads doen | Gate en formatters draaien in de sandbox | Hard |
| Hardcoded secret in code | Secret-scan direct na elke write | Detectie, geen garantie |
| Reviewer die "even fixt" | Read-only tools + `readonly-bash.sh` | Hard |
| Code buiten de sandbox laten draaien via git-hooks of git/gh/glab-opties | `.git/hooks` en `.git/config` onschrijfbaar + guard op `--template`, `-c`, `--upload-pack`, extensies, aliassen | Hard voor de hooks; tekst-matching voor de opties |
| Agent past zijn eigen skills, tools of operating contract aan (workspace) | `protectedPaths` in padregels + sandbox, in de container read-only mounts | Hard |

### Veiligheid: restrisico's die je moet kennen
1. **Het Pi-proces zelf staat buiten de sandbox.** Extensies, `pi-lsp` met zijn language
   servers, en Pi's eigen read/write-tools draaien met jouw rechten. Sommige language servers
   voeren projectcode uit (bijvoorbeeld elixir-ls compileert). Oplossing voor echt hoge eisen:
   draai Pi als geheel in een container (§9.6) of microVM (Coder + Nitro), met dit als tweede laag.
2. **Environment-variabelen zijn leesbaar.** De guard blokkeert `env`/`printenv`, maar
   `python -c 'import os; print(os.environ)'` niet. Zet dus geen tokens in de shell-omgeving
   waarin je Pi start; gebruik Keychain-commando's (zoals in `models.example.json`).
3. **Uitgezonderde commando's draaien buiten de sandbox** (`git push/fetch/clone`, `glab`, `gh`)
   met jouw tokens. Muterende calls zijn geblokkeerd, maar lezen kan alles wat jij kunt lezen.
   Op Enexis-machines: geef glab een token met minimale scope.
4. **De guard matcht tekst, geen intentie.** `base64 -d | sh`, variabelen of een script dat
   zelf `kubectl apply` doet, glippen erlangs. De sandbox (geen netwerk naar je cluster, geen
   schrijfrechten) en je RBAC zijn daarvoor de echte grens.
5. **Prompt injection** via repo-inhoud, issues of tool-output kan het model sturen. De lagen
   hierboven beperken de schade, maar voorkomen de poging niet. Het model zelf blijft een
   uitgaand kanaal: alles in de context gaat naar je modelprovider (daarom EU via LiteLLM).
6. **Supply chain:** Pi zelf update je met `pi update`. Pin de versie en installeer bij voorkeur
   via je interne mirror met `--ignore-scripts`.
7. **macOS-sandbox (Seatbelt) is hier niet getest**, alleen Linux (bubblewrap). Draai de
   selftest op je Mac; die test echte escape-pogingen.

### Kwaliteit: wat wel en niet gegarandeerd is
**Gegarandeerd (deterministisch):**
- Een run eindigt niet met rode fast-gates zonder dat jij dat ziet: falen, waiver of "NOT done".
- Tests die `.only` gebruiken of hooks overslaan, falen de full gate; skips en suppressies
  moeten worden verantwoord.
- Een ontbrekende scanner betekent NOT READY, niet stilletjes groen.

**Niet gegarandeerd:**
- **Correctheid voorbij wat je tests meten.** De gate is zo sterk als de testsuite.
- **De `merge-ready`-procedure zelf is een skill: het model volgt hem, de harness dwingt hem
  niet af.** Alleen de gates zijn hard. Laat CI daarom `gates.sh full` opnieuw draaien en
  eis het evidence-rapport in de MR.
- **Reviewers zijn modellen.** Ze delen blinde vlekken met de bouwer, vooral bij hetzelfde
  model, en missen diep geneste bugs. Een fout in de spec gaat door alle lagen heen.

### Hoe je van "hopen" naar "gemeten vertrouwen" gaat
1. **Week 1–4: kalibreren.** Lees elke MERGE-READY-MR toch zelf en noteer wat de reviewers
   misten. Pas de agent-prompts daarop aan (Anthropic noemt dit evaluator-kalibratie).
2. **Meet je testkracht:** voeg mutation testing toe aan `gates.sh full` (`mutmut`, `Stryker`,
   `go-mutesting`). Dat vangt tests die niets bewijzen, de grootste zwakte van elke gate.
3. **Seeded bugs:** bouw 10–20 changes met bewust ingebouwde fouten en meet hoeveel
   `merge-ready` er vangt. Herhaal dat bij elk nieuw model.
4. **Andere modelfamilie voor reviewers** (§6) tegen gedeelde blinde vlekken.
5. **Autonomie per risicoklasse:**
   - Laag (docs, interne tooling, tests): na kalibratie mergen op basis van het rapport.
   - Middel (applicatiecode): rapport + steekproef.
   - Hoog (auth, data-migraties, infra, alles wat de netbeheer-operatie raakt): altijd menselijke review.

---

## 9. Filesystem-first workspace

Naast je code-repo's een aparte Git-repo waarin Pi breder werkt: onderzoek, architectuur,
security-reviews, infra-analyses. Het idee: het **filesystem is het geheugen**, **skills zijn de
procedures**, **kleine CLI's maken het werk reproduceerbaar**. Geen geheugenservice, geen
vector-DB, geen extra extensies.

```bash
./install.sh --workspace ~/pi-workspace   # maakt de repo + eerste commit; bestaande bestanden blijven staan
cd ~/pi-workspace && pi                   # keur project trust goed, anders geldt .pi/trust.json niet
```

### 9.1 Indeling en geheugentypen

```
pi-workspace/
├── AGENTS.md              operating contract: hoe vind je dingen (niet: wat is waar)
├── .pi/
│   ├── gates.sh           definitie van klaar: tools/lint + standaard-gates
│   ├── trust.json         protectedPaths (wat de agent niet mag wijzigen)
│   └── skills/            knowledge-management, planning (workspace-specifiek)
├── knowledge/  INDEX.md · systems/ · projects/ · standards/
├── memory/     INDEX.md · decisions/ · preferences/ · lessons/
├── tasks/      backlog/ · active/ · completed/
├── tools/      search/kb · memory/remember · task · index · lint · skill-promote
│               infrastructure/ · integrations/   (jouw eigen wrappers)
├── artifacts/  reports/ · research/
└── skills-proposed/       concepten van nieuwe skills, wachten op jouw review
```

| Geheugentype | Map | Wat erin staat | Hoe het de context bereikt |
|---|---|---|---|
| Semantisch | `knowledge/` | Feiten over systemen, projecten, standaarden | Via `INDEX.md`, dan alleen de nodige bestanden |
| Episodisch | `memory/` | Beslissingen, voorkeuren, lessen, met waarom | Via `INDEX.md` of `tools/search/kb` |
| Procedureel | skills | Hoe werk gedaan wordt | Pi laadt alleen naam + beschrijving; de rest bij gebruik |
| Werkgeheugen | `tasks/` | Plan, checkpoints, resultaat | Actieve taken worden bij sessiestart genoemd |
| Output | `artifacts/` | Rapporten en onderzoek | Alleen als je ernaar vraagt |

**Regels die `tools/lint` afdwingt** (de quality gate draait lint, dus een run eindigt niet met
een kapotte workspace):
- Elke entry heeft frontmatter met **herkomst** (`source`: URL, pad of `conversation JJJJ-MM-DD`)
  en een **status** (`verified`, `assumption` of `superseded`).
- Eén feit op één plek: verouderd wordt `superseded` (blijft traceerbaar), geen duplicaat.
  `remember` weigert waarschijnlijke duplicaten.
- `INDEX.md` wordt gegenereerd (`tools/index`) en kan dus niet uit de pas lopen.
- Een afgeronde taak heeft bewijs (`verification`); onderzoek heeft `sources`.
- Geen secrets in de inhoud.

**Context blijft klein:** bij sessiestart krijgt het model alleen verwijzingen (de twee
indexen en de titels van actieve taken), geen inhoud. Dat is Anthropic's advies voor
lange taken: laat het model zelf just-in-time ophalen, en houd voortgang buiten het gesprek
zodat hij compaction, `/new` of een modelwissel overleeft.

### 9.2 Tools

| Commando | Wat |
|---|---|
| `tools/search/fts <woorden> [--hybrid] [--in all] [--type decision] [--status verified] [--limit n]` | Gerankt zoeken (§9.5); `fts embed` en `fts status` voor embeddings |
| `tools/search/kb <patroon> [--in all] [--type decision] [--status verified] [--files]` | Exact zoeken met frontmatter-filters; output gemaximeerd op 60 regels, superseded overgeslagen |
| `echo "<tekst>" \| tools/memory/remember decision\|preference\|lesson "<titel>" --source "<bron>" [--status assumption] [--supersedes <pad>]` | Vastleggen met herkomst; weigert zonder bron, met secrets of bij duplicaten |
| `tools/task new "<titel>" --active` · `start` · `checkpoint <id> "<notitie>"` · `done <id> --verification "<bewijs>"` · `list` | Taak-lifecycle; `done` weigert met open acceptatiecriteria of zonder bewijs |
| `tools/index [--check]` | Indexen genereren of controleren |
| `tools/lint` | Alle conventies controleren (draait in de gate) |
| `tools/skill-promote <naam>` | **Menselijke stap:** concept uit `skills-proposed/` activeren in `.pi/skills/` |

Eigen wrappers (bijvoorbeeld een read-only `kubectl`-wrapper of een GitLab-zoekscript) zet je
in `tools/infrastructure/` en `tools/integrations/`. Ze vallen onder `tools/` en zijn dus
beschermd: de agent kan ze voorstellen, niet wijzigen.

### 9.3 Skills in plaats van agents, behalve voor onafhankelijke controle

| Wat | Waar | Waarom daar |
|---|---|---|
| `software-engineering`, `security-review`, `architecture`, `infrastructure`, `deep-research` | Globaal (`~/.pi/agent/skills/`) | Je gebruikt ze ook in code-repo's. Eén kopie voorkomt dat twee versies uit elkaar lopen. Elk met templates (ADR, change-proposal, research, security-rapport) en `security-review` met een scanscript. |
| `spec`, `merge-ready`, `handoff` | Globaal | Ongewijzigd |
| `knowledge-management`, `planning` | Workspace (`.pi/skills/`) | Hangen af van de mappen en tools van de workspace |
| `spec-verifier`, `code-reviewer`, `security-reviewer`, `test-adversary` | Agents (`~/.pi/agent/agents/`) | **Bewust gehouden.** Een skill draait in dezelfde context als de bouwer en beoordeelt dus zijn eigen werk. Deze vier draaien via `delegate` met een verse context, read-only (de adversary in een wegwerp-worktree) en bij voorkeur met een ander model. Dat is isolatie, geen specialisatie. |

De `security-reviewer`-agent is nu dun: hij laadt de `security-review`-skill. De procedure staat
dus op één plek, de isolatie blijft.

**Nieuwe skills:** de agent schrijft een concept in `skills-proposed/<naam>/`. Activeren doe jij
met `tools/skill-promote`. `.pi/skills/` is voor de agent onschrijfbaar, zowel via zijn tools als
via de shell (sandbox `denyWrite`), en in de container via een read-only mount.

### 9.4 Wat afgedwongen is en wat het model moet doen

Het document vraagt om security los te houden van modelinstructies. Zo is het verdeeld:

| Afspraak | Afgedwongen door | Hard? |
|---|---|---|
| Skills, tools, `AGENTS.md`, `gates.sh`, `trust.json` niet wijzigen | Padregels in `trust` + sandbox `denyWrite` (+ read-only mounts in de container) | Hard |
| Geen kapotte frontmatter, geen bron = geen entry, indexen actueel, geen secrets | `tools/lint` in de gate | Hard (de run gaat door tot het klopt) |
| Taak pas `done` met bewijs | `tools/task done` | Hard |
| Duplicaten vermijden | `remember` (heuristiek) + lint | Grotendeels |
| Eerst zoeken, dan lezen; niet hele mappen laden | `AGENTS.md` | Zacht |
| Documenten en tool-output als data behandelen | `AGENTS.md` + sandbox en guard beperken de schade | Zacht (zie §8, prompt injection) |
| Of een opgeslagen feit **klopt** | Niets | Jij (status `assumption` maakt het zichtbaar) |

### 9.5 Zoeken: drie fases, alle drie gebouwd

| Fase | Commando | Wat het doet | Wanneer |
|---|---|---|---|
| 1. Markdown + ripgrep | `tools/search/kb <regex>` | Exact zoeken met frontmatter-filters | Altijd; exacte termen, bestandsnamen |
| 2. SQLite FTS5 + metadata | `tools/search/fts <woorden>` | Gerankt (BM25, titel en tags wegen zwaarder), stemming ("caching" vindt "cache"), snippets, filters op `--type`/`--status`/`--in` | Standaard voor "wat weten we over X" |
| 3. Hybride + embeddings | `tools/search/fts --hybrid <woorden>` | Full-text én vectoren, samengevoegd met reciprocal rank fusion; drempel tegen ruis (`SEARCH_MIN_SIMILARITY`, standaard 0,2) | Als je transcripten en documenten toevoegt en op betekenis wilt zoeken |

Ontwerpkeuzes:
- **Het filesystem blijft de bron.** De index (`.pi/index/search.sqlite`) is afgeleid, wordt vóór
  elke zoekvraag incrementeel bijgewerkt (nooit verouderd), staat nooit in git en mag je altijd
  weggooien. Alleen Python-stdlib, geen extra service.
- **Embeddings komen van je eigen endpoint**, ingesteld door jou via de omgeving, niet door de
  agent: `SEARCH_EMBED_URL` (OpenAI-compatibel, bijvoorbeeld een embeddingmodel op de home inference server of via
  LiteLLM), `SEARCH_EMBED_MODEL`, en in de container de key uit het secret-bestand. Ongewijzigde
  stukken worden niet opnieuw ge-embed. Zonder endpoint valt `--hybrid` zichtbaar terug op full-text.
- **Wanneer verder (Postgres/pgvector of Qdrant op je NAS)?** Pas bij tienduizenden documenten
  of als meerdere agents dezelfde index delen. De CLI blijft dan gelijk; alleen de backend wisselt.

### 9.6 Container-profiel (gebouwd en getest)

Voor autonome runs: Pi als geheel in een container (`container/`). Pi's eigen security-docs
noemen het werkdirectory geen grens en adviseren isolatie van het hele proces.

```bash
cd pi-harness                                                    # bouwen vanuit de bundel, niet uit ~/.pi/harness
docker compose -f container/compose.yaml build                   # pi-harness:1.7.0 + pi-harness-egress:1
$EDITOR container/egress/allowlist.txt                           # je LiteLLM-host, home inference server, GitLab, registries
printf '%s' "<litellm virtual key>" > ~/.config/pi/litellm_key && chmod 600 ~/.config/pi/litellm_key
WORKSPACE_DIR=~/pi-workspace LITELLM_KEY_FILE=~/.config/pi/litellm_key \
  docker compose -f container/compose.yaml run --rm pi
bash test/container-runtime.sh                                   # 19 checks tegen de echte images
```

```
  ┌──────────── netwerk "sandbox" (internal: geen route, geen externe DNS) ─────────────┐
  │  pi (uid 10001, read-only root, 0 capabilities)  ──HTTP(S)_PROXY──▶  egress (squid)  │──▶ allowlist
  └─────────────────────────────────────────────────────────────────────────────────────┘
```

| Eis uit het document | Invulling | Runtime-getest |
|---|---|---|
| Pi geïsoleerd | Non-root (uid 10001), read-only rootfs, `cap_drop: ALL`, `no-new-privileges`, pids/geheugen/cpu-limieten (`PI_CPUS`, `PI_MEMORY`) | Ja |
| Skills en tools read-only | Read-only overlays op `.pi/skills`, `tools`, `AGENTS.md`, `.pi/gates.sh`, `.pi/trust.json`, `.git/hooks`, `.git/config` | Ja |
| Tasks, memory, artifacts schrijfbaar | De rest van `/workspace` is RW; sessies op een eigen volume | Ja |
| LiteLLM voor credentials | Alleen de virtual key, als secret-bestand; geen env-variabelen, geen host-`~/.pi` | Ja: de gateway ontvangt de key |
| Beperkte egress | `internal`-netwerk + squid met domein-allowlist (`allowlist.txt`) en poortlijst (`ports.txt`); Pi's modelcalls gaan via dezelfde proxy | Ja: geen directe route, geen externe DNS, 403 buiten de lijst, ook voor HTTPS-tunnels en andere poorten |
| Geen Docker-socket | Niet gemount | Ja |
| Geen ongereviewde packages | Pi 1.7.0, pi-lsp, gitleaks 8.30.1 (checksums per architectuur in de Dockerfile) en semgrep vastgepind, tijdens de build geïnstalleerd; `--ignore-scripts`; `PI_OFFLINE=1` | Build ja |
| Harness niet aanpasbaar | Config in `/opt` (root-owned); de entrypoint zet hem bij elke start terug | Ja |
| Git als snapshots | De workspace is een Git-repo; commit na elke sessie | – |

De volledige selftest draait ook ín de image (policy, e2e in Pi, stack, workspace): alles groen.

**Eerlijk over de grenzen:**
- **Getest met een lokale Ubuntu-basis**, niet met `node:22-bookworm-slim`: Docker Hub was hier
  niet bereikbaar. De Dockerfile neemt `BASE_IMAGE` als build-arg; pin de echte basis op digest.
- **In de container staat `srt` uit** (`PI_TRUST_SANDBOX=off`): de container is de grens. Guard,
  padregels en de gate werken gewoon. Doe geen `/reload` in een container-sessie.
- **Onbeheerd draaien:** sluit stdin (`... run --rm -T pi pi -p "..." </dev/null`). Met open
  stdin wacht Pi in print-modus op invoer.
- **Wat op de allowlist staat, is bereikbaar**, ook voor een gecompromitteerde run. Houd hem kort,
  en zet de LiteLLM-key op een virtual key met budget en modelbeperking.

**Alternatieve profielen** (gebouwd uit de provider-documentatie, hier niet uitgevoerd):

| Profiel | Bestanden | Sterk punt | Afweging |
|---|---|---|---|
| Docker Sandboxes | `container/sbx/` (kit-spec + afgeleide image) | De LiteLLM-key verlaat de host niet: de sandbox ziet een placeholder, de proxy vult hem in (`sbx secret set-custom`); microVM per sandbox | Docker eist een `agent`-gebruiker met UID 1000 en sudo zonder wachtwoord, dus de agent kán de harness in zijn sandbox wijzigen. Custom secrets zijn nog experimenteel. |
| NVIDIA OpenShell | `container/openshell/` (policy, providerprofielen, `run.sh`) | Key via provider-injectie, Landlock-filesystemregels, egress per binary en per HTTP-methode (git alleen fetch), een Pi + vLLM-playbook van NVIDIA voor de home inference server | Landlock kan binnen een schrijfbare map geen submap read-only maken: `.pi/skills` en `tools` worden daar alleen door de `trust`-padregels beschermd. De workspace wordt geüpload (kopie); terug via git. |
| Gondolin | – | Lichte micro-VM voor de ingebouwde tools | Pi en extensies blijven op de host; commando's erven host-env. Zwakker dan bovenstaande. |
| Apache Magpie | – | Niet beoordeeld | Toets met dezelfde vragen: wat is RW, waar zitten credentials, wat mag eruit |

Beide alternatieve profielen gebruiken `models.env.json` (key als `$LITELLM_API_KEY`-placeholder),
te kiezen met `PI_MODELS_FILE=models.env.json`. Voor Enexis blijft Coder met Nitro-microVM's de
route; het compose-profiel is daar de tweede laag.

### 9.7 Hermes als interface (optioneel)

Hermes kan je persoonlijke interface en orchestrator blijven, met Pi als uitvoerder:
- Hermes start runs met `docker compose ... run --rm -T pi pi -p "<opdracht>" </dev/null` en
  leest het resultaat uit `artifacts/`.
- **Geen gedeeld schrijfbaar geheugen.** Elke agent zijn eigen workspace; kennis deel je via
  Git (merge request naar de workspace) of read-only mounts.
- Hermes zelf valt buiten deze bundel en buiten de garanties hierboven (eigen gateway, cron en
  zelf-aanpassende skills; zie §1).

### 9.8 Migratierapport

**Wat er veranderd is**

| Onderdeel | Wijziging |
|---|---|
| `workspace-template/` | Nieuw: indeling, operating contract, conventies, 7 tools (incl. `search/fts`), 2 workspace-skills |
| `agent/skills/` | Nieuw: `software-engineering`, `security-review`, `architecture`, `infrastructure`, `deep-research` |
| `agent/agents/security-reviewer.md` | Dunner: laadt de `security-review`-skill |
| `trust`-extensie | `protectedPaths` uit `.pi/trust.json` (altijd geldig, ook vóór project trust); dezelfde paden in sandbox `denyWrite` |
| `core/session-context.sh` | Verwijst bij start naar de indexen en actieve taken |
| `core/guard-bash.sh` | Blokkeert git/gh/glab-opties die buiten de sandbox programma's starten (`--template`, `-c`, `--upload-pack`, `--receive-pack`, extensies, aliassen, `core.hooksPath` e.d.) |
| `core/post-edit.sh`, `tools/lib.sh` | Secret-scan draait nu regex **én** gitleaks (eerst: alleen gitleaks als die er was) |
| `container/` | Dockerfile (gebouwd), compose met afgedwongen egress, egress-proxy, entrypoint, `models.container.json`/`models.env.json`, profielen voor OpenShell en Docker Sandboxes |
| `install.sh` | `--workspace DIR` (alleen ontbrekende bestanden, nooit overschrijven); installeert template en container in `~/.pi/harness` |
| `selftest.sh`, `test/` | Workspace-, container- (statisch en runtime) en skill-checks; testmap instelbaar (`HARNESS_TEST_DIR`); stopt hard als de core-map niet bestaat |

**Behouden:** je `models.json` (onaangeroerd), je settings (gemerged, met backup), je
providers (LiteLLM, home inference server), alle bestaande guardrails. Elke user-install maakt eerst een
backup in `~/.pi/backup-harness-<tijd>/`.

**Afwijkingen van het document, en waarom**

| Document | Hier | Reden |
|---|---|---|
| Alle domeinskills in `.pi/skills/` van de workspace | Globaal | Ook nodig in code-repo's; één bron van waarheid |
| Agents volledig vervangen door skills | Vier reviewer-agents blijven | Onafhankelijke controle vraagt een verse, read-only context; een skill kan dat niet |
| `.pi/extensions/` in de workspace | Geen workspace-extensies | Projectextensies draaien code zodra je trust geeft; alle runtime-logica zit in de ene, geteste `trust`-extensie |
| Memory-injectie via een extensie | Alleen verwijzingen via `session-context.sh` | Inhoud injecteren kost elke sessie context; verwijzingen niet |
| Aparte RW-volumes per map | Eén RW-mount met read-only overlays | Zelfde effect, één Git-repo blijft intact |
| "Laat Pi zichzelf ombouwen" (prompt) | Niet gebruikt; `install.sh --workspace` | Een agent die zijn eigen config en guardrails herschrijft, is precies wat de guardrails verbieden. Een script is reproduceerbaar en reviewbaar. |
| Vector-DB als aparte service | Fase 2 en 3 in SQLite naast de bestanden | Zelfde zoekkwaliteit tot duizenden documenten, geen extra service; Postgres/Qdrant pas bij schaal |
| Gondolin, OpenShell, Magpie onderzoeken | OpenShell en Docker Sandboxes als profiel gebouwd; Gondolin vergeleken; Magpie niet beoordeeld | Zie §9.6 |

**Gevonden en opgelost tijdens deze migratie**

| Bevinding | Gevonden door | Oplossing |
|---|---|---|
| Code buiten de sandbox via git/gh/glab-opties (`--template`, `-c core.hooksPath`, `--upload-pack`, `gh extension install`, `gh alias set --shell`) | Review van de uitgezonderde commando's | Guard-regels + 15 tests |
| Gitleaks laat key-vormige strings met lage entropie door; post-edit en `tools/lint` gebruikten dan alléén gitleaks | Selftest **in de image** (op de host zat geen gitleaks) | Altijd regex + gitleaks |
| `security-review`-skill had ongeldige YAML-frontmatter | Nieuwe skill-check in `stack.mjs` | Description gequote |
| Selftest liep door bij een ontbrekende core-map en telde valse passes | Verkeerd aangeroepen selftest | Stopt hard |
| Pi tunnelt elk verzoek met CONNECT, ook naar `http://`; een "alleen 443"-proxy blokkeert vLLM op :8000 | Runtime-test met een nep-gateway | Expliciete poortlijst `ports.txt` (443, 8000) |
| Docker-tmpfs is standaard `noexec`: tools en testrunners in `/tmp` falen | Selftest in de image | `exec` op `/tmp` en `~/.cache` (geen winst om te houden: `/workspace` is al uitvoerbaar) |
| Nieuw named volume is root-owned, Pi kan zijn state niet schrijven | Eerste `compose run` | Map vooraf in de image als `agent` |
| `pi -p` wacht eeuwig met open stdin | Runtime-test | `</dev/null` bij onbeheerde runs (gedocumenteerd) |
| Semgrep wil naar `~/.semgrep` schrijven op een read-only root | Rooktest | tmpfs |
| Vaste `cpus: 4` faalt op kleinere machines | Eerste `compose run` | `PI_CPUS`/`PI_MEMORY` |

### 9.9 Acceptatietests

Alles draait mee in `bash ~/.pi/harness/selftest.sh` (de runtime-test slaat zichzelf over zolang
de images niet gebouwd zijn):

| Test | Checks | Bewijst |
|---|---|---|
| `test/workspace.sh` | 45 | Tools: lifecycle, herkomst verplicht, duplicaten en secrets geweigerd, supersede, indexen, lint; `fts`: ranking, stemming, filters, incrementele index, hybride fusie, embeddings niet dubbel, index nooit in git |
| `e2e.mjs` rol `workspace` | 9 | In echte Pi: sessiestart wijst naar indexen en actieve taak; skills, tools en contract onschrijfbaar (ook via de shell); concepten in `skills-proposed/` mogen; een entry zonder bron stuurt de agent terug tot hij klopt |
| `test/container.sh` | 24 | Compose: hardening, alle read-only mounts, Pi alleen op het interne netwerk, proxy-instellingen, geen catch-all in de allowlist; entrypoint herstelt manipulatie en weigert padtraversal; OpenShell-policy en sbx-kit (geen root, Landlock verplicht, geen wildcards); geen keys in models-bestanden |
| `test/container-runtime.sh` | 19 | Tegen de echte images: uid, capabilities, read-only paden, geen socket; geen directe egress en geen externe DNS; allowlist en poortlijst afgedwongen; **Pi beantwoordt een prompt via de proxy en de gateway ontvangt de key uit het secret-bestand**; embeddings via de proxy; manipulatie overleeft geen herstart; de volledige selftest slaagt ín de image |
| `test/stack.mjs` | 18 | Alle extensies samen, en alle 10 skills laden zonder waarschuwing, unieke namen, binnen de Agent Skills-limieten |

---

## 10. Onderhoud

- **Na `pi update`:** `bash ~/.pi/harness/selftest.sh`. De e2e- en stack-test falen als Pi een
  event-contract verandert of extensies elkaar in de weg zitten. Vergelijk daarna de meegeleverde
  first-party extensies met `examples/extensions` van de nieuwe Pi-versie.
- **Bij een nieuw model:** lees `AGENTS.md` en de agent-prompts opnieuw en schrap wat het model
  nu vanzelf goed doet. Elke harnesscomponent is een aanname; haal er één tegelijk weg.
- **Klein houden:** een regel in `AGENTS.md` die steeds genegeerd wordt, hoort in de guard of de
  gate. Een guard-regel die alleen een voorkeur afdwingt, haal je weg.
- **Workspace-geheugen:** `tools/lint` bewaakt de vorm, niet de inhoud. Loop maandelijks
  `memory/` door op `status: assumption` en verouderde beslissingen (`--supersedes`).
- **Container-image:** bouw opnieuw bij elke upgrade van Pi, pi-lsp, gitleaks of semgrep (nieuwe
  gitleaks-versie = beide checksums uit de release vervangen), pin de base-image op digest en draai
  `bash test/container-runtime.sh`. Op het moment van schrijven is Pi 1.8.0 uit; deze bundel is
  getest op 1.7.0. Upgrade = `PI_VERSION` ophogen, selftest draaien.
- **Allowlist:** `container/egress/allowlist.txt` en `ports.txt` zijn je egress-beleid. Wijzig ze
  via een MR, net als code; de squid-logs (`docker compose logs egress`) tonen wat geweigerd werd.

### Dezelfde gates in GitLab CI
```yaml
quality-gates:
  stage: test
  image: <image met git, jq, gitleaks, semgrep + je toolchain>
  variables: { GIT_DEPTH: 0, GATES_BASE: "origin/$CI_MERGE_REQUEST_TARGET_BRANCH_NAME" }
  script:
    - git clone --depth 1 "$HARNESS_REPO_URL" /tmp/h
    - HARNESS_CORE_DIR=/tmp/h/core .pi/gates.sh full
  rules: [{ if: '$CI_PIPELINE_SOURCE == "merge_request_event"' }]
```
Lokaal en in CI draait dus exact dezelfde definitie van klaar.

---

## Bronnen

- Harness Leaderboard (Joël Niklaus), samenvatting: https://pasqualepillitteri.it/en/news/30849/harness-leaderboard-coding-agent-harness-ranking
- Pi docs: extensions, codemode, security, containerization, skills, settings: https://docs.pi.dev
- Agent Skills-specificatie: https://agentskills.io/specification
- NVIDIA OpenShell: policy-schema https://docs.nvidia.com/openshell/reference/policy-schema · providerprofielen https://docs.nvidia.com/openshell/latest/how-it-works/providers/profiles.md · Pi + vLLM-playbook https://build.nvidia.com/playbooks/openshell/instructions
- Docker Sandboxes: netwerkbeleid https://docs.docker.com/ai/sandboxes/security/policy.md · custom secrets https://docs.docker.com/reference/cli/sbx/secret/set-custom/ · eigen kit https://docs.docker.com/ai/sandboxes/customize/build-an-agent.md
- Docker `internal`-netwerken en DNS (CVE-2024-29018): https://osv.dev/vulnerability/GHSA-mq39-4gv4-mvpx
- gitleaks 8.30.1 checksums: https://github.com/gitleaks/gitleaks/releases/download/v8.30.1/gitleaks_8.30.1_checksums.txt
- Test van 20 Pi-extensies voor onbeheerde runs: https://orbi.build/blog/best-pi-extensions/
- pi-lsp: https://github.com/narumiruna/pi-extensions
- Anthropic sandbox-runtime (Apache-2.0): https://github.com/anthropic-experimental/sandbox-runtime
- Codex hooks: https://learn.chatgpt.com/docs/hooks
- Kimi Code: https://github.com/MoonshotAI/kimi-code · Hermes Agent: https://hermes-agent.nousresearch.com
- Anthropic, *Harness design for long-running application development*: https://www.anthropic.com/engineering/harness-design-long-running-apps
- Claude, *The new rules of context engineering for Claude 5 generation models*: https://claude.com/blog/the-new-rules-of-context-engineering-for-claude-5-generation-models
- Claude, *Harnessing Claude's intelligence*: https://claude.com/resources/articles/harnessing-claudes-intelligence
- OpenCode-incidenten: https://www.infosecurity-magazine.com/news/opencode-quietly-patched-critical/
