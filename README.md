# TaskPilot

Portable, no-admin task folder for **Microsoft 365 Copilot** and MCP-capable agents. Drop inputs in `Work/<folder>/`, manage the queue in `System/index.html`, and let automation run Copilot, a local CLI agent (OpenCode) or an external orchestrator through one MCP surface. Results land in `Done/<folder>/`. Runs on **Windows** and **Raspberry Pi / Linux**.

- Repo: <https://github.com/nasp2000/taskpilot-folder> · Docs: [`System/README.md`](System/README.md), [`System/SETUP.md`](System/SETUP.md), [`System/AGENT.md`](System/AGENT.md), [`System/MCP.md`](System/MCP.md)

## Features

- **Board `System/index.html`**: tasks collapsed by default, priorities, templates, checkpoints, settings, persisted task filter, snapshots. Settings has blue primary actions and includes schedule, web access, agents, models and updates.
- **Workflow**: `Work/<folder>/` → `Done/<folder>/` (starter examples `Excel`/`Search`; add folders as needed); `System/state/work-ledger.json` tracks processed files; `Example/` drives folder skills in `System/instructions/<folder>/`. Drop-ins start after a 15-min settle wait.
- **Context and verification**: each task gets a bounded context pack, journal and checkpoint; run limits (steps, attempts, tool-output size, timeout, context files) are enforced in code; declared `Done/` outputs are verified non-empty, inside the task folder (`Example/`, `request.*` and `data.json` rejected) and, for folders with a `docgen-spec.json` Office/text deliverable, require `System/Temp/verify/<name>/report.json` with `status: pass` before `DONE`; handovers generated automatically; manual Reopen resets the attempt budget.
- **Folder browser and History**: Work/Done shortcuts and task chips open the TaskPilot folder dialog (click a file to download; **Download ZIP** downloads the current folder). History shows health, **agent metrics** (done/failed/runs, average/total execution time, cost when reported), events, local backups (create/restore with safety backup), snapshots, handovers and logs.
- **Automation**: Windows `TaskPilot-Windows.vbs` bridge + Task Scheduler watcher/keep-awake/auto-paste; Linux/RPi `TaskPilot-Linux.sh`, `pwsh` 7 + cron/systemd. Everything runs with native Windows/Linux scripts; no cloud flow required. **Check for work every 20 min by default (minimum 15, maximum 1440)**.
- **Execution agents**: `System/agents.json` registry: Copilot (Windows-only) and OpenCode CLI (Windows+Linux); enable agent selection in Settings to choose per task. `TaskPilot-Runner.ps1` runs CLI tasks with parallel slots, retries/backoff, quota handling, logs, handovers and validation. See [`System/automations/AGENTS.md`](System/automations/AGENTS.md).
- **Models and fallback**: editable model tables (`System/state/hermes/opencode_llms.md`, `hermes_fallback.md`, `nvidia_llms.json`, `feriados_cn.txt`) via Settings → **Models & fallback** (OpenCode LLMs + Hermes fallback only). Rotation order: OpenCode Free → Gemini API free → NVIDIA API free → OpenCode Go paid (`free_daily` stops after NVIDIA). Per-provider exhaustion/cooldown state resets as implemented; Go usage shown top-right when OpenCode is active and the key file is configured.
- **MCP**: single agent integration surface — `System/scripts/TaskPilot-Mcp.ps1 -Mcp` (16 tools: board + orchestration, stdio). Config generator supports generic `mcpServers`, `opencode` and `vscode`; wrappers `TaskPilot-Mcp.cmd`/`.sh`; direct CLI for automation. See [`System/MCP.md`](System/MCP.md).
- **Docgen and tools**: `System/scripts/docgen.*` fills Office/text templates from `Example/` + verifies (pptx pixel diff; docx/xlsx structural + page count) and delivers only on pass. Optional portable tools (e.g. FreePlots, SolidCraft, Blender) install only on first declared task use into `System/Software/`, stable/portable versions, SHA-256 verified, no admin, no bundled binaries.
- **Updates**: Settings → **Update now** (single button) plus **Allow automatic and manual updates**; unchecking disables auto-update and the button; warning that local source changes are lost on update; backups in `System/Archive/update-backups/`; daily auto-update at 04:30; full-file hash guard rejects stale open pages; page reloads after update.
- **Native migration**: `System/scripts/Import-Tarefas.ps1` imports legacy Tarefas tasks, sessions and selected model table (PowerShell only, `-DryRun`, idempotent).

**Scope rule:** TaskPilot defines tasks, schedule, wake-up, execution and validation. Agents integrate through **TaskPilot MCP only**. External channels and orchestration (email/chat, webhooks, polling, housekeeping) live in the external agent/orchestrator configuration, never in TaskPilot.

## Quick start

1. Copy the repo or use `System/scripts/Sync-TaskPilot.ps1 -SourceDir <repo> -TargetDir <runtime>` to update a live TaskPilot folder without losing its tasks/settings, `Work/`, `Done/`, state, logs, Archive or Software.
2. Launch through the root launcher: Windows `TaskPilot-Windows.vbs`; Linux/RPi `bash TaskPilot-Linux.sh` (`pwsh` 7). Optional LAN web page on port 8098 (`Install-TaskPilotScheduler.ps1 -Web` or Settings). Opening `System/index.html` directly is read-only.
3. First LAN web use: user and password start empty; open the page, click **Open Settings** on the “Web login is not set” notice, fill **Web page user**, **Web page password** and **Confirm web page password**, then save. Only a SHA-256 hash is stored; the page reloads and requires HTTP Basic auth from then on, and every reload shows the notice until both are set.
4. In **Settings**, confirm **Check for work every** (default 20, minimum 15 min), schedule, parallel slots, agents, model tables and updates; **Save settings** applies schedule/services. Use **New request** on the board or drop files/`request.txt` in `Work/<folder>/`.
5. MCP agents: generate config with `pwsh -NoProfile -File System/scripts/TaskPilot-Mcp.ps1 -Root . -Config` (or `-ConfigFormat opencode|vscode`, Windows `powershell.exe -ExecutionPolicy Bypass`), or run CLI `... -Command list|get|add|claim|update|complete|block|approve|reject`.

## Requirements, layout, security

Windows PowerShell 5.1 + .NET; Copilot Edge/Chrome; Office only for COM rendering (optional). Linux/RPi PowerShell 7 (`pwsh`); optional LibreOffice/poppler; cron. No admin installs, cloud DB or server required.
Root: `TaskPilot-Windows.vbs`, `TaskPilot-Linux.sh`, `Work/` (+ `Example/`), `Done/`, `System/` (board `System/index.html`, rules, scripts, state, tools, Archive).

- **Local bridge** binds `127.0.0.1`; state changes need `X-TaskPilot: 1`. **Web server** binds `0.0.0.0:8098`; starts open when no user/password is configured (so the first visit can set them), then all routes require HTTP Basic auth. Plaintext passwords are never stored; trusted LAN only (no TLS). If credentials are set with an incomplete pair, the server refuses to start.
- **Board integrity**: all board writes use a local write mutex, snapshot `System/Archive/index-snapshots/index-YYYYMMDD-HHMMSS.html`, atomic temp-write/replace with post-write verification and rollback attempt, and integrity checks (duplicate task IDs, invalid states, `nextId`). Boards are recovered from the latest valid snapshot after corruption (`Repair-TaskPilotBoardFromSnapshot`). **OneDrive/SharePoint sync is not a distributed lock**: use one writer machine; do not edit the live board from two synced machines at once.
- **MCP permissions**: `taskpilot_update` accepts only agent-owned fields (`state`, `lastProgress`, `missing`, `output`, `checkpoint`, `checkpointReady`, `attempts`, `failures`, `claimedAt`, `retryAfter`, `archivedAt`), matching `System/AGENT.md`; user/template fields (`agent`, `model`, `folder`, `priority`, `session`, model policy fields) are rejected with `field not allowed` and changed only via board UI/add. Active task claims are exclusive: a second `taskpilot_claim` is rejected until the claim is stale (`staleMinutes`, default 60) or the owner finishes it.
- No secrets in tasks, skills, logs or `System/index.html`; use OS credential store/env. After moving/copying, rerun tool helper / scheduler installer to refresh paths in `mcp.json`, cron, systemd or Task Scheduler; see [`System/PORTABILITY.md`](System/PORTABILITY.md).
- **Tests**: native PowerShell tests (Windows PowerShell 5.1 + pwsh 7, no Node/Python/browser required): `pwsh -NoProfile -File System/tests/Test-TaskPilot.ps1` or `powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\tests\Test-TaskPilot.ps1` — see [`System/tests/README.md`](System/tests/README.md).

## License

MIT — see [`LICENSE`](LICENSE). Issues/PRs welcome; read [`CONTRIBUTING.md`](CONTRIBUTING.md). No company/client data, credentials or personal paths.
