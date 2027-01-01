# TaskPilot — first run and setup

First-run guide for the owner/agent: what works with local scripts, and the order to set it up. Pilot: `System/PILOT.md`; tick `System/setup-status.md`. **User view:** root only `TaskPilot-Windows.vbs`/`TaskPilot-Linux.sh`, `Work/`, `Done/`, `System/`; **`System/` internal**.

## Short answer & matrix

- **Tasks/files (native):** tasks, `Work/` → `Done/`, folder skills, ledger, archive, snapshots, docgen, runner and web page run with local PowerShell/Bash scripts on Windows and Linux/RPi; no admin and no cloud flow or external service dependency.
- **Local automation:** Windows `TaskPilot-Windows.vbs` hidden bridge + `System/index.html` → Task Scheduler `TaskPilot-Watch`/`TaskPilot-Awake` + auto-paste; Linux/RPi `TaskPilot-Linux.sh` + cron/systemd. Optional LAN web page on port 8098.
- **Agents:** Microsoft 365 Copilot (browser auto-paste on Windows), OpenCode CLI and any MCP agent; one integration surface — TaskPilot MCP (`TaskPilot-Mcp.ps1 -Mcp`). External channels/notifications are configured in the external agent/orchestrator, not here.
- **Frameworks:** rules follow · tasks/`Work/`+`Example/`/skill/`Done/` · drop-ins/checkpoint/ledger/Archive/DB/log · `System/index.html` · local automation (`TaskPilot-Windows.vbs` / `TaskPilot-Linux.sh`, `Install-TaskPilotScheduler.ps1`) · MCP agents (OpenCode/Hermes/other) · optional portable tools from `System/Software/` · secrets never stored in the folder.

## First contact prompt (paste into Copilot/MCP agent with the folder)

```
You are looking at the TaskPilot folder for the first time. Read in order:
1. System/SETUP.md, System/README.md, System/AGENT.md
2. System/setup-status.md (what is already checked)
3. System/PILOT.md and System/automations/ (AGENTS.md, HERMES.md, LINUX_RPI.md, WINDOWS_WATCHER.md, WEB_SERVER.md)
4. System/index.html JSON blocks id="taskpilot-tasks" and id="taskpilot-templates"; Work/Done/System folders list

Then answer:
A. What is ready/missing for TaskPilot end to end (tasks, drop-ins, checkpoints/resume, ledger JSON, archive, maintenance audit)?
B. Numbered setup plan: (1) steps you can do inside TaskPilot with current tools; (2) steps needing human/admin (optional tools, Copilot browser session, etc.).
C. Acceptance test for each step.

Do not change/create/share/publish/enable anything yet. Do not touch settings or tenant resources without my explicit confirmation. If you cannot do a step here, say so and give the exact manual step.
```

Approve folder-level steps only; update `System/setup-status.md` as each passes.

## Ordered setup (acceptance tests)

1. **Folder:** local folder or synced copy; test `System/index.html`/`Work/` open, auto-save persists; others `System/CLONE.md`.
2. **Single writer:** one machine owns the live `System/index.html`; use `Sync-TaskPilot.ps1` for clean source → live updates.
3. **Bridge/automation:** `TaskPilot-Windows.vbs` → `http://127.0.0.1:47800/`; **Settings → Save settings** installs `TaskPilot-Watch` (every `everyMinutes`, default 20) + `TaskPilot-Awake`, auto-paste; test persisted, `Install-TaskPilotScheduler.ps1 -Status`, `watch.log`; **Run now** `TaskPilot-Watch.ps1 -Once -RunNow`.
4. **Pilot (`System/PILOT.md`):** `parallelism: 1`, board task + drop-in (`System/pilot/`); verify outputs, `Archive/T<n>.json`, snapshots, ledger, DB, log, rescan skip, checkpoint/resume.
5. **Examples → skill:** `Example/` change → LEARN FIRST; `System/instructions/<folder>/instructions.md` + `learning.json` updated before work; no Done copies.
6. **Detector:** native `TaskPilot-Watch.ps1` via Task Scheduler (Windows) or cron/systemd (Linux/RPi) (`-Once -DryRun` first; Startup fallback).
7. **MCP agent:** generate config with `TaskPilot-Mcp.ps1 -Config`; authenticate clients; test `taskpilot_list`, `taskpilot_get`, `taskpilot_add`, `taskpilot_claim`, `taskpilot_update`, `taskpilot_complete` and agent permissions (`taskpilot_update` rejects user/template fields).
8. **Web page (optional):** first visit open with empty user/password; set user + password twice in Settings; reload and verify Basic auth; `Install-TaskPilotScheduler.ps1 -Web` at boot.
9. **Audit:** due day `lastAuditDate` != today → `System/audits/audit-YYYY-Www.md`, `INDEX.md`, `FOLLOW-UP.md`, `maintenance-state.json`, Audit row/log; `Maintain-TaskPilot.ps1 -DryRun`; proposals only.
10. **FreePlots/optional tools:** first declared use installs stable portable tool into `System/Software/` with SHA-256; test `data-stats`; else omit or `BLOCKED`.
11. **Parallelism:** 1 until proven; then 2 different folders/tools.
