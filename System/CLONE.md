# Clean copy for another user / OneDrive

Each copy is **independent**: one owner, OneDrive, Copilot, own `System/index.html`, `Work/`, `Done/`, `System/Archive/`, `System/Skills/`, ledger, database, settings. Others submit via **Teams** (`System/automations/TEAMS.md`) unless given a copy. Start from a **clean master** — never a working copy with tasks, outputs, personal data, logs or credentials.

## Clean master checklist

- [ ] `System/index.html`: `tasks: []`, `nextId: 1`, default `settings` (schedule, everyMinutes 20, parallelism 1, staleMinutes 60, notifyTeams true, maintenance default), templates block (`System/scripts/sync_templates.ps1` applied).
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
3. Teams intake: own Power Automate flow(s) under **their** connection to **their** OneDrive/Team (`TEAMS.md`); never reuse another's Flow URL (`TASKPILOT_FLOW_URL` per-user secret).
4. Run `System/PILOT.md`; tick `System/setup-status.md`. Configure own schedule, `everyMinutes` (default 20, min 15), parallel (keep 1 for pilot), maintenance, notifyTeams.
5. Templates: edit `System/task_templates.json`, run `powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\sync_templates.ps1` **in that copy**; copies drift by design.

## Do not carry over

Old tasks/history unless taking over same work (copy all, verify paths/ledger, warn `notBefore`/checkpoints may refer to old IDs); Flow URLs/tokens, Teams notification state, browser file handles (IndexedDB per profile), Copilot Credits/admin settings; confidential examples.

## One copy per OneDrive

Never two watchers/flows on one OneDrive from different PCs: mutex `Local\TaskPilotWatch` per machine. One active watcher (or Flow trigger) per copy; on desktop + laptop run watcher on one. Teams requesters never need the OneDrive (`TEAMS.md`).
