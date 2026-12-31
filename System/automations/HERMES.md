# Hermes / Joana orchestration (English, Windows + Linux)

TaskPilot keeps Hermes as the orchestrator (Joana) while TaskPilot owns the board, model policy, runner, logs and handover. No old Tarefas markdown files or bash/Python helpers are required.

## Files
- `System/automations/HERMES_PROMPT.md` — English Joana prompt installed into the Hermes cron job.
- `System/scripts/TaskPilot-Hermes.ps1` — native CLI for Hermes: `prompt`, `install-job`, `status`, `import-models`, `eligible`, `qget`, `qdetect`, `mark-limit`, `mode`, `hold`, `brief-similarity`, `launch`, `gate`, `notify`.
- `System/scripts/TaskPilot-Models.ps1` — shared free→Go quota, peak, cooldown, rate-limit detection and brief guard (used by the runner too).
- `System/state/hermes/` — runtime (ignored): `opencode_llms.md`, `feriados_cn.txt`, `quota.state`, `cooldown`, `mode`, `runs/`, `heavy-*.lock`, `notifications.jsonl`.

## Install / update the Hermes job
`pwsh -NoProfile -File System/scripts/TaskPilot-Hermes.ps1 -Root <in-use-folder> -Command install-job -Enable`
Windows: same with `powershell.exe -NoProfile -ExecutionPolicy Bypass -File ...`.

The command discovers Hermes (`-HermesHome`, `HERMES_HOME`, or `%USERPROFILE%\.hermes` / `~/.hermes`), backs up `cron/jobs.json`, updates the existing Tarefas job (or creates `taskpilot-tick`), sets the English prompt, TaskPilot root workdir, schedule from `everyMinutes`, and preserves existing `skills` (e.g. `joana-email`) and delivery target. Restart the Hermes scheduler/gateway if it caches jobs.

## External integrations (all English)
- Email/IMAP wake + completion email stay with Hermes (`joana-email` skill/config); email intake creates/updates TaskPilot tasks via `TaskPilot-Mcp.ps1` CLI.
- Telegram stays as the Hermes job delivery target; send deltas only on real changes.
- Boards/API checks use existing Hermes tooling; results are written to TaskPilot task progress, never to old Tarefas files.
- `TaskPilot-Hermes.ps1 -Command notify` appends structured events to `System/state/hermes/notifications.jsonl` for the orchestrator to send.

## Model policy (ported from Tarefas)
- Copy a Tarefas model list with `-Command import-models -SourceDir <Tarefas folder>` (copies `modelos/opencode_llms.md` and `feriados_cn.txt`; refreshes `recommendedModels`).
- Task fields: `modelPolicy` (`normal`, `free_daily`, `free_unlimited`, `paid`), `modelFree`, `modelGo`, `modelUnlimited`; an explicit `model` always wins.
- Selection: free first then Go; daily Lisbon reset; peak windows block DeepSeek; free-only mode / cooldowns / holds respected; `AUTH_ERROR` blocks the task.
- Runner classifies failed logs: FREE_LIMIT/PAID_LIMIT reopens the task and updates quota/cooldown; AUTH_ERROR becomes BLOCKED.

## Sync to the in-use folder
Keep the repo folder clean (only project files). Deploy/sync into the active folder with:
`pwsh -NoProfile -File System/scripts/Sync-TaskPilot.ps1 -SourceDir <repo> -TargetDir <in-use folder> [-DryRun]`
It copies whitelisted source files, merges the target task/settings block, preserves Work/Done/state/Archive/Software/skills/logs and backs up replaced files under `System/Archive/sync-backups/`.
