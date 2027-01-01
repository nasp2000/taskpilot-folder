# TaskPilot automations — agent guide

## Scope rule
TaskPilot automates requests/tasks and generates deliverables/software only. One agent integration surface only: TaskPilot MCP. TaskPilot defines the task and owns schedule/wake-up; the agent executes via MCP. External integrations (email/chat, webhooks, intake relays, polling, housekeeping) are configured and executed by the external agent/orchestrator (e.g. Hermes/Joana), not inside TaskPilot.

# Optional execution agents (Copilot / OpenCode / future agents)

TaskPilot core needs no external agent: the existing watcher handles Copilot tasks. Optional agents are configured in
`System/agents.json` (embedded in `System/index.html` as `taskpilot-agents` by `System/scripts/sync_templates.ps1`).

## Built-in registry

| Agent | `platforms` | Kind | Behaviour |
|---|---|---|---|
| `copilot` | `windows` | `copilot` | Browser M365 Copilot prompt/auto-paste flow (Windows Task Scheduler 20-min wake, wait up to 180 s for task start, detached follow-up pulls next on close). |
| `opencode` | `windows`, `linux` | `cli` | Runs `opencode run` per task via `TaskPilot-Runner.ps1` detached `-Chain` (no shell). |

On **Linux/Raspberry Pi** the UI selector lists only OpenCode (Copilot is Windows-only in the default registry); on
**Windows** it lists Copilot and OpenCode. To add another service/agent, add an entry to `agents.json` with `id`, `name`,
`kind`, `platforms`, and (for `kind: "cli"`) `command`/`commandPaths`, `args`, optional `modelArgs`, `titleArgs`,
`modelsArgs`, `timeoutMinutes`, `recommendedModels`; run `sync_templates.ps1`.

## Enabling and using

1. In **Settings → Enable execution agent selection**, choose the default agent (options depend on this OS; on Linux/OpenCode the Copilot card is hidden and the **Agents** panel is the default).
2. In **New request / Rewrite**, select the agent (and optional model for CLI agents; empty = CLI default). Tasks store
   `agent` and `model` in the JSON board; legacy tasks without `agent` behave as Copilot.
3. Copilot tasks are processed by `TaskPilot-Watch.ps1` (non-Copilot tasks are skipped by the Copilot watcher).
   The watcher wakes every 20 min, pastes the prompt, waits up to 180 s for the task to start (board change), then spawns `TaskPilot-CopilotFollow.ps1` (detached). The follow-up waits for the task to close and immediately runs one watcher scan to launch the next runnable Copilot task (same 20-min/one-slot flow; covers tasks, Work drop-ins and Example/learning prompts; continuity via checkpoint/`lastProgress` in the browser chat; no session ID/token/cost/model rotation).
   CLI-agent tasks are processed by `System/scripts/TaskPilot-Runner.ps1`:
   - automatically when the watcher runs (`TaskPilot-Watch.ps1` launches a detached `-Once -Chain` only if a runnable CLI-agent task exists and no fresh active CLI task; waits up to 180 s for start);
   - manually: `pwsh -NoProfile -File System/scripts/TaskPilot-Runner.ps1 -Root <root> -Once [-DryRun]`
     (Windows: `powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\TaskPilot-Runner.ps1 ...`);
   - optional task `-TaskId T1`, `-AgentId opencode`, `-TimeoutSeconds`; the chain stops when no runnable task remains and immediately pulls the next one after each close.
4. The runner claims the task (`STARTED`, attempts++, claimedAt), launches the CLI in the folder root, writes
   `System/logs/runs/T<n>-YYYYMMDD-HHMMSS.log`, updates the board (`DONE`/`REVIEW`/`BLOCKED`), syncs
   `Done/<folder>/T<n>.handover.md`, and records `System/logs/runner.log` + `System/state/runner-state.json` (gitignored).
   Missing CLI command or failed/timed-out run leaves the task `BLOCKED` with the log path in `missing`; review tasks
   stop in `REVIEW` and wait for Approve/Reject.
5. Models/panel: `GET /api/agent-models/<agent>` (bridge or web, header `X-TaskPilot: 1`) or
   `TaskPilot-Runner.ps1 -ListModels -AgentId opencode` lists models from the agent CLI (`modelsArgs`); the board model
   field offers recommended models first (`recommendedModels` in `agents.json`) and all CLI models as suggestions.
   When agent selection is enabled the board shows an **Agents** panel: queued/running/review counts, last runner
   state (`GET /api/agent-status`), **Run agent now** (`POST /api/agent-run` -> background `-Once` pass) and Refresh.
6. Policy (`System/runner.json`): `dailyLimit` (0 = unlimited; counts started CLI runs per local day), and `peak`
   (`enabled`, `start`/`end` `HH:mm`, `weekdays` `Mon..Sun`, `skipDuringPeak`, `blockedModelPatterns` wildcard model
   patterns). Held tasks stay `NEW`/`REOPEN`; runner state becomes `HOLD` with `holdReason` (shown in the Agents panel);
   explicit `-TaskId` also respects policy.
7. Parallelism: CLI runner (and `taskpilot_launch`) respects `settings.parallelism` (1–4; UI 1/2); compatible tasks (different/non-nested folders, no shared `tools`) may run concurrently, others wait. The browser Copilot agent remains one prompt at a time in its single browser chat; no session ID/token/cost/model rotation applies to Copilot. Policy holds/daily limits still apply per CLI task.
8. Service: one 20-min supervisor only — `Install-TaskPilotScheduler.ps1` installs the watcher schedule (Task Scheduler on Windows, cron on Linux/RPi). The optional continuous runner service (`taskpilot-runner.service` / Task Scheduler `TaskPilot-Runner` 60s loop) was removed from Settings; `Install-TaskPilotScheduler.ps1 -RunnerOnly -Runner` remains an explicit manual option. Status reports `RunnerInstalled` when present.
9. Control: panel **Pause/Resume** (`POST /api/agent-pause` `{paused:true|false}` → `System/state/runner-paused.txt`, runner
   reports `HOLD`/`paused by user`) and **Stop running** (`POST /api/agent-cancel` `{taskId:"T1"}` → kills that task's
   CLI process and returns it to `REOPEN` with log). `GET /api/agent-status` includes `paused`.
10. Sessions: `GET /api/agent-sessions/<agent>` (bridge/web, `X-TaskPilot: 1`) or `TaskPilot-Runner.ps1 -ListSessions -AgentId opencode`
   lists CLI sessions (`id`, `title`, timestamps) using `sessionsArgs`; the task field `session` is passed to the CLI via
   `sessionArgs` (`--session`) and the UI offers them in a datalist.
11. Native Tarefas import: `System/scripts/Import-Tarefas.ps1 -TarefasDir <dir> -Root <root> [-DryRun] [-IncludeClosed] [-Force]`
   parses `entrada.md` tasks, `estado.md` session fallbacks and `modelos/opencode_llms.md` selected models into native
   TaskPilot tasks (`agent=opencode`, `model`, `session`, folder `Imported`) and `agents.json` `recommendedModels` (free
   then Go order); native PS only, idempotent (`Imported from Tarefas T<n>` marker), no Tarefas files/code at runtime.
12. Discovery: `commandPaths` (`~` expanded), `command` in PATH, or env `TASKPILOT_<AGENT_ID>_COMMAND` (e.g.
   `TASKPILOT_OPENCODE_COMMAND`). The command is executed directly with arguments (no shell), `TASKPILOT_TASK_ID`,
   `TASKPILOT_ROOT`, `TASKPILOT_AGENT` are set; working directory is the TaskPilot root.

No Tarefas/Python/hermes files are used. All paths derive from `-Root`; runner state/logs are runtime-only and gitignored.
