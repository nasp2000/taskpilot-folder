# Clean copy for another user / OneDrive

Each TaskPilot copy is **independent**: one owner, one OneDrive, one Copilot, its own `index.html`, `Work/`, `Done/`, `System/Archive/`, `System/Skills/`, ledger, database and settings. Other users submit work through **Teams** (`System/automations/TEAMS.md`) unless they get their own copy. When the folder goes to another user's OneDrive, start from a **clean master copy** — never hand over a working copy with tasks, outputs, personal data, logs or credentials.

## Distribute from a master

Keep a master folder (e.g. `TaskPilot-master`) and copy it to the new OneDrive. The master must be clean:

- [ ] `index.html`: `tasks: []`, `nextId: 1`, default `settings` (schedule, everyMinutes 30, parallelism 1, staleMinutes 60, notifyTeams true, maintenance default), templates block present (`System/scripts/sync_templates.ps1` already applied).
- [ ] `Work/`: only the empty folders + `Example/` starter subfolders; no live files, no `request.txt`, no real examples with company data (replace examples with generic ones).
- [ ] `Done/`: empty folders only (or empty).
- [ ] `System/Temp/`: empty.
- [ ] `System/Archive/`: no `T*.json`, no `index-snapshots/*.html`, no `state-snapshots/*.json`; keep README.
- [ ] `System/state/work-ledger.json`: `{"schema":"taskpilot.work-ledger.v1","updated":"...","files":{}}`.
- [ ] `System/state/maintenance-state.json`: empty `lastAuditDate`/`lastAuditWeek`/`lastAuditReport`, `openFollowUps: 0`.
- [ ] `System/state/watch-state.json` and `System/state/watch-leader.json`/locks removed; `System/Temp/locks/` empty.
- [ ] `System/audits/`: README/INDEX/FOLLOW-UP with no rows (no previous reports).
- [ ] `System/instructions/`: only README (no per-folder instructions from old examples).
- [ ] `System/database/TaskPilot_Database.xlsx`: tables empty (keep headers/validations/Readme); no Runs/Deliverables/Instructions/Skills data.
- [ ] `System/logs/execution.md` reset to header; `System/logs/watch.log`, `last-scan-utc.txt`, `teams-notified.json`, `archive/` cleaned.
- [ ] `System/setup-status.md`: boxes unticked (blank template).
- [ ] `System/Skills/`: keep generic seeds (`README.md`, `freeplots-mcp.md`); remove skills holding copy-specific learnings/data unless useful and sanitized.
- [ ] `System/Software/`: optional user tools only (`FreePlots.exe`); automation needs nothing here. Confirm licence allows sharing and verify its hash.
- [ ] No personal files, emails, tokens, API keys, Flow URLs, OneDrive paths or usernames anywhere.
- [ ] Docs are in English (as in this folder).

Manual reset is enough; if you script it, test with `-DryRun` and never run it on a live copy without a backup.

## After copying to the new OneDrive

1. Open `index.html` in Edge/Chrome from the synced folder. If `nextId`/tasks are not empty, clean them first (the **Archive completed** button only removes archived tasks, so a clean master matters).
2. **Save index.html** once and pick that file → "auto-save on".
3. If the new owner wants the Windows watcher: create the Startup shortcut to `System\scripts\TaskPilot-Watch.cmd` (no admin); run `TaskPilot-Watch.ps1 -Once -DryRun` once. Verify the script resolves the folder from its own location (works with spaces/accents in the path).
4. If they want Teams intake: create their own Power Automate flow(s) under **their** connection pointing to **their** OneDrive path and their Team/channel (`TEAMS.md`). Flow URLs/connections belong to each owner; do not copy another user's Flow URL (`TASKPILOT_FLOW_URL` is a per-user secret).
5. If they want the Copilot Studio agent: create/publish it under their own account/tenant with the instructions from `COPILOT_STUDIO.md` and knowledge pointed at their folder (`index.html` path differs per OneDrive).
6. Run the pilot in `System/PILOT.md` in the new copy and tick `System/setup-status.md`.
7. Each copy configures its own schedule, `everyMinutes` (default 30), parallel setting (keep 1 for the pilot), maintenance days/time and notifyTeams.
8. Template changes: edit `System/task_templates.json` then run `powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\sync_templates.ps1` **in that copy** so `index.html` embeds the same definitions. Copies drift independently by design; re-sync from the master when you want to distribute an update.

## What not to carry over

- Working tasks/History from the old copy (fresh start) unless the new owner is taking over the same work — in that case copy everything, verify the paths/ledger, and tell them `notBefore`/checkpoints may refer to old IDs.
- Power Automate flow URLs/tokens, Teams notification state, browser file handles (IndexedDB is per browser profile), Copilot Credits or admin settings.
- Real example files with confidential data; use generic examples or none.

## One copy per OneDrive

Do not run two watchers/flows against the same OneDrive from different PCs: local mutex (`Local\TaskPilotWatch`) is per machine. Keep one active watcher (or one Flow trigger) per copy. If the owner uses desktop + laptop, run the watcher on one of them and let the other only edit the page/reload. Teams requesters never need the OneDrive: they use the Teams channel (`TEAMS.md`).
