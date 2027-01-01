# TaskPilot

Portable, no-admin task folder for **Microsoft 365 Copilot** (or any MCP-capable agent). Drop inputs in `Work/<folder>/`, use `System/index.html` as board; automation wakes Copilot / a Flow / an MCP agent and results land in `Done/<folder>/`. Runs from disk, USB, OneDrive/SharePoint sync folder or network share on **Windows** and **Raspberry Pi / Linux**.

- Repo: <https://github.com/nasp2000/taskpilot-folder> · Docs: [`System/README.md`](System/README.md), [`System/SETUP.md`](System/SETUP.md), [`System/AGENT.md`](System/AGENT.md)

## Features

- **Board `System/index.html`**: tasks, folders, templates, checkpoints, settings, snapshots; works closed; optional bridge + LAN web page.
- **Workflow**: `Work/<folder>/` → `Done/<folder>/` (starter examples `Excel`/`Search`; add your own folders as needed); `System/state/work-ledger.json` tracks processed files; Copilot never edits `Work/`; drop-ins after 15-min settle; `Example/` → `System/instructions/<folder>/`.
- **Automation**: Windows `TaskPilot-Windows.vbs` bridge + Task Scheduler watcher/keep-awake/auto-paste; Linux/RPi `pwsh` 7 + cron (`TaskPilot-Linux.sh`, `Install-TaskPilotScheduler.ps1`); optional Power Automate; web page `:8098` (HTTP Basic auth once user/password are set on first use).
- **Docgen/MCP**: `System/scripts/docgen.*` fills Office/text templates from `Example/` + verifies; `TaskPilot-Mcp.ps1` (`taskpilot_list/get/add/claim/update/complete/block/approve/reject`).
- **Optional execution agents**: enable **agent selection** in settings to choose Copilot (Windows) or OpenCode (Windows/Linux) per task; registry in `System/agents.json` (extend with more CLI agents), runner `TaskPilot-Runner.ps1` writes logs/board states/handover. See [`System/automations/AGENTS.md`](System/automations/AGENTS.md).
- **Native migration**: `System/scripts/Import-Tarefas.ps1` imports Tarefas `entrada.md` tasks, session links and selected model table into TaskPilot tasks/agents (PowerShell only, `-DryRun`, idempotent).
- **Review/update/tools**: `requiresReview` → `REVIEW` until **Approve → DONE** / **Reject**; `T<n>.handover.md`; daily [`Update-TaskPilot.ps1`](System/automations/SELF_UPDATE.md) (`nasp2000/taskpilot-folder`; backups `System/Archive/update-backups/`; `-DryRun`); optional tools FreePlots/SolidCraft/Blender via `tools` → `System/Software/` (SHA-256 + `mcp.json`).

**Scope rule:** TaskPilot automates requests/tasks and generates deliverables/software. Agents integrate through one surface only — TaskPilot MCP (`System/scripts/TaskPilot-Mcp.ps1 -Mcp`); TaskPilot defines each request and owns schedule/wake-up. External integrations (email/IMAP/SMTP, Telegram/Teams/Slack, webhooks, polling, housekeeping) live in the external agent/orchestrator configuration, never in TaskPilot.

## Quick start

1. Copy `TaskPilot-folder` to OneDrive/SharePoint, local folder, USB or network share.
2. Open through the launcher/web page (auto-save without file prompts): Windows `System\scripts\TaskPilot.vbs`; Linux/RPi `bash System/scripts/TaskPilot.sh` (`pwsh` 7); optional LAN page on port 8098. Opening `System/index.html` directly is read-only.
3. **Settings** (shown as **Copilot settings** only while Copilot is the active agent on Windows) → **Save settings** (installs watcher) and use **TaskPilot updates → Check/Update now** for repo updates (daily auto-update 04:30 runs with the watcher). On Linux/OpenCode the Copilot card is hidden and the **Agents** panel is shown instead.
4. Create board request or drop files/`request.txt` in `Work/<folder>/`; examples in `Work/<folder>/Example/`; Copilot follows `System/AGENT.md`.
5. MCP agents: register `taskpilot` from `System/Software/mcp.json` or `pwsh -NoProfile -File System/scripts/TaskPilot-Mcp.ps1 -Root . -Command list`.

## Requirements, layout, security

Windows PowerShell 5.1 + .NET; Copilot Edge/Chrome; Office only for COM rendering (optional). Linux/RPi PowerShell 7 (`pwsh`); optional LibreOffice/poppler; cron. Only Microsoft 365 Copilot needs an account; no admin installs, cloud DB or server.
`TaskPilot-Windows.vbs` / `TaskPilot-Linux.sh` (root launchers) · `Work/` (+ `Example/`) · `Done/` · `System/` (board `System/index.html`, rules, scripts, state, tools).
- Local bridge binds `127.0.0.1`; state changes need `X-TaskPilot: 1`. Web server binds `0.0.0.0:8098`; user/password are empty on first use, then **all routes require HTTP Basic auth** once both are set; plaintext never stored; trusted LAN only (no TLS).
- No secrets in tasks, skills, logs or `System/index.html`; use OS credential store/env. After moving/copying rerun tool helper / scheduler installer to refresh paths in `mcp.json`, cron, systemd or Task Scheduler; see [`System/PORTABILITY.md`](System/PORTABILITY.md).

**Updates in the UI:** **Settings** → **TaskPilot updates** → **Update now**. Checkbox **Allow automatic and manual updates** (checked by default): unchecking disables the daily auto-update schedule and the Update button; checking shows a warning that local changes to TaskPilot source files are lost on update (backups under `System/Archive/update-backups/`; tasks/settings, `Work/`/`Done/`, state, tools and skills are preserved). Reload after an update. APIs: `/api/update/status`, `/api/update` (bridge/web, `X-TaskPilot: 1`).

## Tests

Native PowerShell tests (no Node/Python/browser; Windows PowerShell 5.1 + pwsh 7): `pwsh -NoProfile -File System/tests/Test-TaskPilot.ps1` or `powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\tests\Test-TaskPilot.ps1` — see [`System/tests/README.md`](System/tests/README.md).

## License

MIT — see [`LICENSE`](LICENSE). Issues/PRs welcome; read [`CONTRIBUTING.md`](CONTRIBUTING.md). No company/client data, credentials or personal paths.
