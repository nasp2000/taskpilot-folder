# TaskPilot self-update from GitHub

`System/scripts/Update-TaskPilot.ps1` updates program files from <https://github.com/nasp2000/taskpilot-folder> (`main`), no git/admin. Local source edits are overwritten (backed up first); tasks/settings, Work/Done and user data are preserved.

**Updated:** `System/scripts/`, `System/automations/`, `System/Skills/`, `System/pilot/`, `System/tests/`, `System/*.md`, `System/task_templates.json/.md`, `System/agents.json`, `System/runner.json`, `README.md`, `CONTRIBUTING.md`, `LICENSE`, `.gitignore`, `.gitattributes`, `TaskPilot-Windows.vbs`, `TaskPilot-Linux.sh`; `System/index.html` merges source with local `taskpilot-tasks` block (tasks/nextId/settings/updated kept). **Preserved:** `Work/`, `Done/`, `System/state/`, `System/logs/`, `System/Archive/` (except backups), `System/Software/`, `System/Temp/`, `System/instructions/`, `System/audits/`, `System/database/`, `System/templates/`, `System/setup-status.md`, `.git/`.

**Safety:** HTTPS `api.github.com`+`codeload.github.com` (exact-SHA zip); zip validated (single root, no absolute/`..`); whitelisted paths only; `System/index.html` validated before write (source+merged JSON valid; tasks/settings kept); backups `System/Archive/update-backups/<YYYYMMDD-HHMMSS>/`; failed write rolls back; `.sh` chmod +x Linux/RPi. State `System/state/update-state.json` (`commit`,`previousCommit`,`updatedAt`,`lastChecked`,`changedFiles`,`backup`); log `System/logs/update.log`; commit match→no update unless `-Force`.

**Manual:**
```
powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\Update-TaskPilot.ps1 -Root <root> [-DryRun]
pwsh -NoProfile -File System/scripts/Update-TaskPilot.ps1 -Root <root> [-DryRun]
```
Offline `-ArchivePath <zip>` (opt `-CommitSha <id>`), `-Force`; exit `0` up-to-date/updated or skipped when updates are disabled in Settings, `1` error (network/invalid archive/validation); unchanged on error. UI **Allow automatic and manual updates** unchecked disables the auto-update schedule and API update (`Updates are disabled in Settings`).

**UI/save safety:** after a successful update the page reloads automatically. Save APIs require the full-file `baseHash` from `/api/block`; saves from stale pre-update pages get `409 conflict`, and the updater marks the local task block (`_selfUpdate`) so old open pages cannot overwrite new source. A browser refresh after updating is still safe.

**Schedule:** installer adds self-update: Windows hidden task `TaskPilot-Update` daily **04:30** (network available; `Update-TaskPilot.ps1 -Root <root>`); Linux/RPi tagged cron `# taskpilot:TaskPilot-Update` (`30 4 * * *`). `-Status`→`SelfUpdateInstalled=true/false`. `NoSelfUpdate` option on the watcher install removes/skips `TaskPilot-Update`; `-Remove` removes watcher+`TaskPilot-Tools-Update`, `TaskPilot-Update`; web `-Remove` unchanged. Folder moved→rerun installer. Git clones: `git pull`; updater works but leaves tree modified.
