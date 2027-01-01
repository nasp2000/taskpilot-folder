# Clean copy for another user / OneDrive

Each copy is **independent**: one owner, OneDrive, Copilot, own `System/index.html`, `Work/`, `Done/`, `System/Archive/`, `System/Skills/`, ledger, database, settings. Others submit via shared `Work/` drop-ins or MCP unless given a copy. Start from a **clean master** — never a working copy with tasks, outputs, personal data, logs or credentials.

## Clean master checklist

- [ ] `System/index.html`: `tasks: []`, `nextId: 1`, default `settings` (schedule, everyMinutes 20, parallelism 1, staleMinutes 60, maintenance default), templates block (`System/scripts/sync_templates.ps1` applied).
- [ ] `Work/`: only starter example folders (`Excel`, `Search`, each with `Example/`); no live files, `request.txt`, company examples. Users add their own `Work/<folder>/` folders later.
- [ ] `Done/` empty folders; `System/Temp/` empty.
- [ ] `System/Archive/`: no `T*.json`, `index-snapshots/*.html`, `state-snapshots/*.json`; keep README.
- [ ] `System/state/work-ledger.json`: `{"schema":"taskpilot.work-ledger.v1","updated":"...","files":{}}`.
- [ ] `System/state/maintenance-state.json`: empty `lastAuditDate`/`lastAuditWeek`/`lastAuditReport`, `openFollowUps: 0`.
- [ ] `System/state/watch-state.json`, `watch-leader.json`/locks removed; `System/Temp/locks/` empty.
- [ ] `System/audits/`: README/INDEX/FOLLOW-UP no rows; `System/instructions/`: only README.
- [ ] `System/database/TaskPilot_Database.xlsx`: tables empty (keep headers/validations/Readme).
- [ ] `System/logs/execution.md` reset to header; `watch.log`, `last-scan-utc.txt`, `teams-notified.json`, `archive/` cleaned.
- [ ] Docs in English.

Manual reset enough; scripting: `-DryRun`, never live copy without backup.

## New owner setup

1. Copy master to their OneDrive; verify `System/index.html` opens/saves.
2. Windows watcher: Startup shortcut to `System\scripts\TaskPilot-Watch.cmd` (no admin); `TaskPilot-Watch.ps1 -Once -DryRun`; root resolves from script location (spaces/accents).
3. Intake: use local `Work/` drop-ins or MCP; no shared flow URLs or external automation credentials belong in the folder.
4. Run `System/PILOT.md`; tick `System/setup-status.md`. Configure own schedule, `everyMinutes` (default 20, min 15), parallel (keep 1 for pilot), maintenance.
5. Templates: edit `System/task_templates.json`, run `powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\sync_templates.ps1` **in that copy**; copies drift by design.

## Do not carry over

Old tasks/history unless taking over same work (copy all, verify paths/ledger, warn `notBefore`/checkpoints may refer to old IDs); tokens/secrets, notification state, browser file handles (IndexedDB per profile), admin settings; confidential examples.

## One copy per OneDrive

Never two watchers on one synced folder from different PCs: mutex `Local\TaskPilotWatch` per machine. One active watcher and one writer per copy; on desktop + laptop run watcher on one.
