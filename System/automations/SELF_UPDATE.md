# TaskPilot self-update from GitHub

`System/scripts/Update-TaskPilot.ps1` updates the TaskPilot program files from the public repository
<https://github.com/nasp2000/taskpilot-folder> (branch `main`) without git, without admin and without overwriting user data.

## What is updated

- source files: `System/scripts/`, `System/automations/`, `System/Skills/`, `System/pilot/`, `System/*.md` docs,
  `System/task_templates.json/.md`, `README.md`, `LICENSE`, `.gitignore`, `.gitattributes`;
- `index.html`: the new source page is merged with the **local `taskpilot-tasks` block** (tasks, nextId, settings and
  updated date are kept). The template block comes from the updated source.

## What is preserved (never overwritten)

`Work/`, `Done/`, `System/state/` (including ledger, configuration and update state), `System/logs/`,
`System/Archive/` (except new backups), `System/Software/` (installed tools), `System/Temp/`,
`System/instructions/` (learned folder skills), `System/audits/`, `System/database/`, `System/templates/`,
`System/setup-status.md` and `.git/`.

## Safety

- Download is HTTPS from `api.github.com` (latest commit SHA) and `codeload.github.com` (zip of that exact SHA).
- Zip entries are validated (single root folder, no absolute paths, no `..`); only whitelisted source paths are extracted.
- `index.html` is validated before writing (both source and merged JSON blocks must be valid); the original tasks/settings are kept.
- Every replaced/created file is backed up under `System/Archive/update-backups/<YYYYMMDD-HHMMSS>/` before writing;
  a failed write rolls back copied files.
- `.sh` files get `chmod +x` on Linux/Raspberry Pi.
- State: `System/state/update-state.json` (`commit`, `previousCommit`, `updatedAt`, `lastChecked`, `changedFiles`, `backup`).
- Log: `System/logs/update.log`.
- No update is applied when the tracked commit already matches, unless `-Force` is passed.

## Manual use

```powershell
# Windows
powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\Update-TaskPilot.ps1 -Root <root>
powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\Update-TaskPilot.ps1 -Root <root> -DryRun
```

```bash
# Linux / Raspberry Pi
pwsh -NoProfile -File System/scripts/Update-TaskPilot.ps1 -Root <root>
pwsh -NoProfile -File System/scripts/Update-TaskPilot.ps1 -Root <root> -DryRun
```

Offline/local archive testing: `-ArchivePath <zip>` (with optional `-CommitSha <id>`) and `-Force`.
Exit code `0` = up to date or updated; `1` = error (network, invalid archive, validation failure); nothing changed on error.

## Automatic schedule

`Install-TaskPilotScheduler.ps1` installs the self-update automatically together with the watcher:

- **Windows**: hidden Task Scheduler task `TaskPilot-Update`, daily at **04:30** (starts when network is available; runs
  `Update-TaskPilot.ps1 -Root <root>` hidden).
- **Linux / Raspberry Pi**: tagged cron line `# taskpilot:TaskPilot-Update` (`30 4 * * *`).

`-Status` prints `SelfUpdateInstalled=true/false`. `-Remove` removes the watcher and both update schedules (`TaskPilot-Tools-Update`,
`TaskPilot-Update`); existing `-Remove` semantics for the web service are unchanged. If the folder is moved, rerun the installer
so the schedule points to the new path.

For development clones with git, `git pull` remains the normal workflow; the updater still works on such a folder but leaves
the working tree modified, so use it for portable/copied TaskPilot folders.
