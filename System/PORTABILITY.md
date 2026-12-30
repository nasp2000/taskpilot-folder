# Portability (any folder, USB or network share)

Self-contained folder; any writable location: local disk (spaces/accents), **USB pen**, **network share** (`\\server\share\...`, OneDrive/SharePoint sync, Samba/NFS), RPi/Linux path. No installer/admin/registry/hardcoded path. Scripts resolve root from own location (`$PSScriptRoot` / `dirname "$0"`) or accept `-Root <path>` / `--root <path>`; bridge/web serve root `System/index.html`; manifests (`System/Software/*.json`) relative.

## Rules

1. Copy folder with structure (`System/index.html`, `Work/`, `Done/`, `System/` incl. `Software`, `Archive`, `Temp`, `state`, `logs`); `System/index.html` at root; relative paths.
2. Spaces/accents ok. Linux/FAT USB without execute bits: `bash TaskPilot-Linux.sh`, `bash System/scripts/docgen.sh`, or `pwsh -File ...`.
3. After moving rerun `System/scripts/Get-TaskPilotTools.ps1`/`.sh` to refresh `System/Software/mcp.json` (absolute tool paths, `taskpilot` MCP root/runner); manifests stay valid (relative); `Done/<folder>/T<n>.handover.md` travels.
4. Tools install/update only in `System/Software/` (no admin); system-installed tools used from system path.

## Platform notes

- **Windows share:** **UNC path** (`\\server\share\...\TaskPilot`) not mapped drive; read/write; reachable at run (`StartWhenAvailable` retries misses); credentials in Windows Credential Manager.
- **USB / moved / changed drive:** rerun `System\scripts\TaskPilot.vbs` (or `.cmd`) + Save in **Copilot settings**, or `Install-TaskPilotScheduler.ps1 -Root "<new path>" -EveryMinutes 30 -Web ...`.
- **Self-update:** `Update-TaskPilot.ps1` downloads source, preserves `Work/`, `Done/`, state, tools, skills, templates; backups `System/Archive/update-backups/`; daily 04:30 when scheduler installed; after move rerun `Install-TaskPilotScheduler.ps1`; `-Root`.
- **Web server (8098)/bridge** host root `System/index.html`; web server **inactive until username/password configured**, then HTTP Basic auth.
- **Windows:** Task Scheduler, Startup shortcut fallback (`TaskPilot-Awake`/watch), `SetThreadExecutionState` keep-awake, auto-paste, Office COM rendering; `-Root`/task action/XML args quoted/XML-escaped; task XML no WorkingDirectory.
- **Linux/RPi:** crontab lines tagged `# taskpilot:...`, systemd user unit (`~/.config/systemd/user/taskpilot-web.service` + `~/.config/taskpilot-web.env`), no auto-paste/keep-awake/COM.
- `System/Software/mcp.json` = absolute host paths (regenerate after move); `*.json` manifests relative.

## Portable test checklist (Linux)

Path with **spaces** (e.g. `/tmp/.../Portable Test/Auto Pilot`):
- `pwsh -NoProfile -File System/scripts/TaskPilot-Watch.ps1 -Root "$PWD" -Once -DryRun -NoOpen`
- `pwsh -NoProfile -File System/scripts/Install-TaskPilotScheduler.ps1 -Root "$PWD" -DryRun`
- `bash System/scripts/TaskPilot.sh -NoBrowser` → `http://127.0.0.1:47800/api/ping` shows space path as root.
Windows: same from Desktop/USB/UNC; `-Status` + tasks point to new path.
