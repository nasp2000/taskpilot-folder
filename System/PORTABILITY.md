# Portability (any folder, USB or network share)

TaskPilot is a **self-contained folder**. It runs from any writable location:

- a local disk folder (including paths with spaces or accents);
- a **USB pen / removable drive**;
- a **network share** (`\\server\share\...`, OneDrive/SharePoint-synced folder, Samba/NFS mount);
- any Raspberry Pi/Linux path or mount point.

No installer, no admin, no registry entries and no hardcoded absolute project path exist in the scripts. Every script resolves the root from its own location (`$PSScriptRoot` / `dirname "$0"`) or accepts `-Root <path>` / `--root <path>`; the bridge/Web servers serve the `index.html` of that root; tools and manifests (`System/Software/*.json`) store paths relative to the root.

## Rules for a portable copy

1. Copy the whole folder with its structure (`index.html`, `Work/`, `Done/`, `System/` incl. `System/Software`, `System/Archive`, `System/Temp`, `System/state`, `System/logs`).
2. The folder must be **writable by the user** (watcher/bridge write `System/state`, snapshots to `System/Archive`, scratch to `System/Temp`, logs, `Done/`, and `index.html`). Read-only shares work for viewing only; the watcher/bridge will log errors.
3. Keep the folder name `TaskPilot-folder` (or any name) and `index.html` at its root (the page and scripts reference everything relative to the root).
4. Paths with spaces/accents are supported on Windows and Linux. On Linux/FAT USB sticks without execute permission bits, run shell launchers as `bash System/scripts/TaskPilot.sh` / `bash System/scripts/docgen.sh` or call `pwsh -File ...` directly.
5. After moving/copying the folder, run `System/scripts/Get-TaskPilotTools.ps1`/`.sh` (or just use the next task) again to refresh `System/Software/mcp.json` (it stores absolute tool paths for MCP clients, including the `taskpilot` board MCP server root and runner). Existing manifests keep working because they are relative to the root; per-task `Done/<folder>/T<n>.handover.md` sidecars travel with the folder.
6. Tools are installed/updated inside `System/Software/` only (portable, no system installation, no admin). A tool already installed on the system is used from its system path and not downloaded again.

## Scheduled tasks / boot services and moving the folder

Windows Task Scheduler tasks (`TaskPilot-Watch`, `TaskPilot-Web`, `TaskPilot-Tools-Update`), Linux cron entries and the systemd user service `taskpilot-web.service` must point to an **absolute** location, because the OS starts them outside any shell. That location is captured when you install/apply the schedule:

- **Windows network share:** register/run from the **UNC path** (`\\server\share\...\TaskPilot`), not a mapped drive letter (drive mappings usually do not exist at boot/logon for the task). The user account running the task needs read/write access and the share must be reachable when the task runs (`StartWhenAvailable` retries misses). If the share needs credentials, connect/persist them in Windows Credential Manager for that user; `StartWhenAvailable` retries misses.
- **USB pen / moved folder / changed drive letter:** re-run `System\scripts\TaskPilot.vbs` (or `TaskPilot.cmd`) and click Save in **Copilot settings**, or run `Install-TaskPilotScheduler.ps1 -Root "<new path>" -EveryMinutes 30 -Web ...` again. The old task/unit points to the old path until refreshed.
- **Self-update from GitHub:** `Update-TaskPilot.ps1` downloads source files into the folder root and preserves all user data (`Work/`, `Done/`, state, tools, learned skills, templates); every replaced file is backed up under `System/Archive/update-backups/`. It is scheduled daily (04:30) when the scheduler is installed. After moving the folder, rerun `Install-TaskPilotScheduler.ps1` so the task/cron still points to the new absolute path; the updater itself resolves paths from `-Root`.
- **Raspberry Pi/Linux:** mount network shares/USB at a stable path (e.g. `/mnt/taskpilot`) and run `TaskPilot.sh` / installer from there. Use a persistent `pwsh` (PATH or `System/Software/pwsh/pwsh`) so cron/systemd can start after reboot; re-run the installer after changing mount point or moving the folder. Network shares must be mounted before cron/systemd start (e.g. `/etc/fstab` `_netdev` or a systemd mount unit) or the watcher logs `WATCH_ERROR` and retries on the next tick (`StartWhenAvailable`-style retry is only Windows; Linux cron has `@reboot` + periodic ticks).
- The **network web server** (port 8098) and **local bridge** host `index.html` from that root on localhost/LAN, so clients do not need direct share access; the web server is **inactive until a username and password are configured** and then always requires HTTP Basic auth. It can serve a folder on a network share or USB like any other root.

## What stays local to the OS (not portable content)

- Windows: Task Scheduler tasks, Startup shortcut fallback (`TaskPilot-Awake`/watch), `SetThreadExecutionState` keep-awake, Copilot window auto-paste, Office COM rendering. Path injection (`-Root`, task action, XML args) is quoted/XML-escaped; task XML no longer relies on a WorkingDirectory.
- Linux/RPi: user crontab lines (tagged `# taskpilot:...`), systemd user unit (`~/.config/systemd/user/taskpilot-web.service` + private env file `~/.config/taskpilot-web.env`), no auto-paste/keep-awake/COM Office.
- `System/Software/mcp.json` contains absolute paths for the host where the helper ran; regenerate it after copying/moving the folder. `System/Software/*.json` manifests store relative executable paths and remain valid after moving.

## Portable test checklist (Linux / current host)

- Copy project to a path with **spaces** (e.g. `/tmp/.../Portable Test/Auto Pilot`) and run:
  - `pwsh -NoProfile -File System/scripts/TaskPilot-Watch.ps1 -Root "$PWD" -Once -DryRun -NoOpen`
  - `pwsh -NoProfile -File System/scripts/Install-TaskPilotScheduler.ps1 -Root "$PWD" -DryRun`
  - `bash System/scripts/TaskPilot.sh -NoBrowser` → `http://127.0.0.1:47800/api/ping` shows the space path as root.
- Windows: the same from a folder on Desktop/USB/UNC; check `-Status` and that tasks point to the new path.
