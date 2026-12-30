# TaskPilot — first run and setup

First-run guide for Copilot/admin/owner: what Copilot can do alone, what needs human/admin, and order. Pilot: `System/PILOT.md`; tick `System/setup-status.md`. **User view:** root only `System/index.html`, `Work/`, `Done/`, `System/`; **`System/` internal**.

## Short answer & matrix

- **Tasks/files:** yes with write actions for `Done/`, `System/Archive/`, `System/instructions/`, `System/state/work-ledger.json`, `System/Archive/index-snapshots/`, `System/database/`, `System/audits/`, `System/logs/`, `System/index.html`.
- **Tenant automation alone:** **not reliably** — Power Automate, Copilot Studio, Teams/Lists, connectors, Copilot Credits are maker/admin. **Local Windows stack** (`TaskPilot-Windows.vbs` hidden bridge + `System/index.html` → Task Scheduler + auto-paste + keep-awake, no admin/Flow) wakes Copilot while unlocked.
- **FreePlots MCP:** local runtime (`System/Software/FreePlots.exe --mcp` or `--mcp-http`); cloud-only Copilot can't reach localhost → test separately or leave `BLOCKED`.
- **Matrix:** rules follow · tasks/`Work/`+`Example/`/skill/`Done/` (file actions; verify write-back) · drop-ins/checkpoint/ledger/Archive/DB/log (file/Excel actions) · `System/index.html` (file-write; approve + snapshot) · Flow A/B/M (maker/admin) · local automation (`TaskPilot-Windows.vbs` Win / `TaskPilot-Linux.sh` RPi; Save settings; no admin; boot web page 8098 `WEB_SERVER.md`) · Copilot Studio/Teams/Lists/permissions/Credits (**admin/maker publishes; admin enables Credits/Cowork/agents**) · FreePlots MCP (PC; token outside folder) · secrets/connectors/DLP (**never handle secrets; admin/owner**).

## First contact prompt (paste into Copilot with the folder)

```
You are looking at the TaskPilot folder for the first time. Read in order:
1. System/SETUP.md, System/README.md, System/AGENT.md
2. System/setup-status.md (what is already checked)
3. System/PILOT.md and System/automations/ (POWER_AUTOMATE.md, WINDOWS_WATCHER.md, COPILOT_STUDIO.md, TEAMS.md)
4. System/index.html JSON blocks id="taskpilot-tasks" and id="taskpilot-templates"; Work/Done/System folders list

Then answer:
A. What is ready/missing for TaskPilot end to end (tasks, drop-ins, checkpoints/resume, ledger JSON, archive, maintenance audit, Teams notify)?
B. Numbered setup plan: (1) steps you can do inside TaskPilot with current tools; (2) steps needing human/admin (Power Automate, Copilot Studio, Teams/Microsoft Lists, Copilot Credits, FreePlots MCP).
C. Acceptance test for each step.

Do not change/create/share/publish/enable anything yet. Do not touch settings or tenant resources without my explicit confirmation. If you cannot do a step here, say so and give the exact manual step.
```

Approve folder-level steps only; tenant steps go to admin/maker. Update `System/setup-status.md` as each passes.

## Ordered setup (acceptance tests)

1. **Tenant folder:** `TaskPilot/` in owner's OneDrive; test `System/index.html`/`Work/` open, auto-save persists; others `System/CLONE.md`.
2. **Permissions/Teams:** only owner edits; others in Teams channel → `Work/Teams/<Sender>/<R-id>/` (`TEAMS.md`); test non-owner can't edit `System/AGENT.md`, member posts.
3. **Bridge/automation:** `TaskPilot-Windows.vbs` → `http://127.0.0.1:47800/`; **Copilot settings → Change → Save settings** installs `TaskPilot-Watch` (every `everyMinutes`) + `TaskPilot-Awake`, auto-paste; test persisted, `Install-TaskPilotScheduler.ps1 -Status`, `watch.log`; **Run now** `TaskPilot-Watch.ps1 -Once -RunNow`; plain file **Save System/index.html** once.
4. **Pilot (`System/PILOT.md`):** `parallelism: 1`, board task + drop-in (`System/pilot/`); verify outputs, `Archive/T<n>.json`, snapshots, ledger, DB, log, rescan skip, checkpoint/resume.
5. **Examples → skill:** `Example/` change → LEARN FIRST; `System/instructions/<folder>/instructions.md` + `learning.json` updated before work; no Done copies.
6. **Detector:** Windows `TaskPilot-Windows.vbs`/`TaskPilot-Watch` (`-Once -DryRun` first; Startup fallback) **or** Flow A + Flow B (`everyMinutes`, gate tasks/pending Work/Example/maintenance; `WINDOWS_WATCHER.md`).
7. **Copilot Studio:** agent `TaskPilot` from `COPILOT_STUDIO.md`, knowledge/actions, published.
8. **Teams users:** channel, flow → `Work/Teams/<Sender>/<R-id>/` + `request.txt`, `settings.notifyTeams`; test post → `<Name> — <title>`, thread replies DONE/BLOCKED.
9. **Audit:** due day `lastAuditDate` != today → `System/audits/audit-YYYY-Www.md`, `INDEX.md`, `FOLLOW-UP.md`, `maintenance-state.json`, Audit row/log; `Maintain-TaskPilot.ps1 -DryRun`; proposals only.
10. **FreePlots:** `--mcp`/`--mcp-http 127.0.0.1:8767`; `data-stats` test; else omit or `BLOCKED`.
11. **Parallelism:** 1 until proven; then 2 different folders/tools.
