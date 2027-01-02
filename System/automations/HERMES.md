# Hermes / Joana orchestration (English, Windows + Linux)

TaskPilot keeps Hermes as the orchestrator (Joana) while TaskPilot owns the board, model policy, runner, logs and handover. No old Tarefas markdown files or bash/Python helpers are required.

## Files
- `System/automations/HERMES_PROMPT.md` — English Joana prompt installed into the Hermes cron job.
- **Agents use only TaskPilot MCP** (`TaskPilot-Mcp.ps1 -Mcp`): board tools plus orchestration tools `taskpilot_eligible`, `taskpilot_qget`, `taskpilot_launch`, `taskpilot_runner_status`, `taskpilot_gate`, `taskpilot_brief_similarity`, `taskpilot_qdetect`. Internal implementation: `System/scripts/TaskPilot-Orchestration.ps1` (not an agent integration surface). Hermes/orchestrators must never run ad-hoc `opencode run`/vision helpers from terminal scratch or create extra OpenCode sessions; task execution and vision belong to the task runner/agent session.
- `System/scripts/TaskPilot-Models.ps1` — shared free→Go quota, peak, cooldown, rate-limit detection and brief guard (used by the runner too).
- `System/state/hermes/` — runtime (ignored): `opencode_llms.md`, `feriados_cn.txt`, `quota.state`, `cooldown`, `mode`, `runs/`, `heavy-*.lock`, `notifications.jsonl`.

## Install / update the Hermes job
`pwsh -NoProfile -File System/scripts/TaskPilot-Orchestration.ps1 -Root <in-use-folder> -Command install-job -Enable` (setup only; agents never call this script)
Windows: same with `powershell.exe -NoProfile -ExecutionPolicy Bypass -File ...`.

The command discovers Hermes (`-HermesHome`, `HERMES_HOME`, or `%USERPROFILE%\.hermes` / `~/.hermes`), backs up `cron/jobs.json`, updates the existing Tarefas job (or creates `taskpilot-tick`), sets the English prompt, TaskPilot root workdir, schedule from `everyMinutes`, and preserves existing `skills` (e.g. `joana-email`) and delivery target. Restart the Hermes scheduler/gateway if it caches jobs.

## External integrations (all English)
- Email/IMAP wake + completion email stay with Hermes (`joana-email` skill/config); email intake creates/updates TaskPilot tasks via `TaskPilot-Mcp.ps1` CLI.
- Telegram stays as the Hermes job delivery target; send deltas only on real changes.
- Boards/API checks use existing Hermes tooling; results are written to TaskPilot task progress, never to old Tarefas files.
- Runner appends task events to `System/state/hermes/notifications.jsonl` for the orchestrator to send; no external delivery inside TaskPilot.

## Model policy (ported from Tarefas)
- Copy a Tarefas model list with `-Command import-models -SourceDir <Tarefas folder>` (copies `modelos/opencode_llms.md` and `feriados_cn.txt`; refreshes `recommendedModels`).
- Task fields: `modelPolicy` (`free_daily` default: OpenCode free → Gemini API free → NVIDIA API free, then blocked until reset; `paid` = Go only when explicitly chosen), `modelFree`, `modelGo`; an explicit `model` always wins.
- Selection: free first then Go; daily Lisbon reset; peak windows block DeepSeek; free-only mode / cooldowns / holds respected; `AUTH_ERROR` blocks the task.
- Runner classifies failed logs: FREE_LIMIT/PAID_LIMIT reopens the task and updates quota/cooldown; AUTH_ERROR becomes BLOCKED.

## Sync to the in-use folder
Keep the repo folder clean (only project files). Deploy/sync into the active folder with:
`pwsh -NoProfile -File System/scripts/Sync-TaskPilot.ps1 -SourceDir <repo> -TargetDir <in-use folder> [-DryRun]`
It copies whitelisted source files, merges the target task/settings block, preserves Work/Done/state/Archive/Software/skills/logs and backs up replaced files under `System/Archive/sync-backups/`.
