# TaskPilot on Raspberry Pi / Linux (PowerShell 7 + cron)

Same board, watcher, checkpoints, ledger, archive, maintenance, `docgen` as Windows, with **PowerShell 7 (`pwsh`)** + user **crontab** (no admin). Windows: `WINDOWS_WATCHER.md`. Requires `pwsh` in `PATH` or `System/Software/pwsh/pwsh` (`TASKPILOT_PWSH` override); `cron`; per-user crontab only.

**Start board:**
```bash
bash TaskPilot-Linux.sh                        # root launcher: hidden bridge background, opens http://127.0.0.1:47800/
bash TaskPilot-Linux.sh -NoBrowser             # headless/RPi
```
Bridge API same as Windows (`/api/ping`, `/api/save`, `/api/status`, `/api/schedule`, `/api/run`). **Copilot settings → Change → Save settings** calls installer (writes cron entries). `Run now` headless (watcher `-NoOpen`).

**Web page + boot:** **Start the web page at boot (accessible on the local network)** adds `TaskPilot-Web.ps1` as systemd user service (`taskpilot-web.service`, `Restart=always`, `WantedBy=default.target`) serving `http://<pi-ip>:8098/` (edits saved to `System/index.html`, snapshot+conflict check). **First-use user/password**: leave both empty for open local access until they are set in Settings (or `-WebUser <u> -WebPass <p>`); only **SHA-256 hash** in `~/.config/taskpilot-web.env` (mode 600) once set. CLI: `pwsh -NoProfile -File System/scripts/Install-TaskPilotScheduler.ps1 -Root "$PWD" -WebOnly -Web -WebUser admin -WebPass "change-me"`; remove `-NoWeb`; status `WebInstalled=`/`WebPort=`. See `WEB_SERVER.md`.

**Schedule (30 min default):**
```bash
pwsh -NoProfile -File System/scripts/Install-TaskPilotScheduler.ps1 -Root "$PWD" -EveryMinutes 30
pwsh -NoProfile -File System/scripts/Install-TaskPilotScheduler.ps1 -Root "$PWD" -Status
pwsh -NoProfile -File System/scripts/Install-TaskPilotScheduler.ps1 -Root "$PWD" -Remove
pwsh -NoProfile -File System/scripts/Install-TaskPilotScheduler.ps1 -Root "$PWD" -DryRun
```
- 2 tagged lines `# taskpilot:TaskPilot-Watch`: `@reboot ...`+periodic. Command: `<pwsh> -NoProfile -File System/scripts/TaskPilot-Watch.ps1 -Root <root> -Once -NoOpen >/dev/null 2>&1`. `-NoOpen` intentional (Flow webhook/clipboard/prompt file; no Windows Copilot desktop). Tags limit `-Status`/`-Remove` to TaskPilot entries; other jobs preserved.
- Cron-expressible intervals (`1,2,3,4,5,6,10,12,15,20,30` min, 60 min, 24 h divisors, 1440) direct; others (e.g. 25 min) use minute cron calling `System/scripts/TaskPilot-Watch-Linux.sh` throttled via `System/state/cron-watch-last-TaskPilot-Watch`. `-DryRun`/`-Remove -DryRun` print Windows task XML preview.
- **Keep-awake Windows-only** (`SetThreadExecutionState`); `-Awake` no-op. Disable blanking/sleep in RPi OS if screen stays on.
- Schedule windows (`settings.schedule.mode`/`start`/`end`), 15-min settle, stale recovery, retries, checkpoints, maintenance enforced every scan.

**Watcher:** cron runs `TaskPilot-Watch.ps1 -Once -NoOpen`: writes `System/state/last-trigger-prompt.txt`, `System/state/watch-state.json`, `System/logs/watch.log`. Cloud: `TASKPILOT_FLOW_URL` in cron env (or `-FlowUrl`) POSTs prompt (`lastMode=flow-webhook`); else clipboard if available (`xclip`/`wl-copy`), prompt file still saved; auto-paste Windows-only. Manual: `pwsh -NoProfile -File System/scripts/TaskPilot-Watch.ps1 -Root "$PWD" -Once -NoOpen`; `-DryRun`; `-RunNow` bypasses closed schedule/settle/cooldown.

**`docgen`:**
```bash
System/scripts/docgen.sh learn --example-dir Work/<folder>/Example --spec-out System/instructions/<folder>/docgen-spec.json
System/scripts/docgen.sh run   --spec System/instructions/<folder>/docgen-spec.json --work-dir Work/<folder> --out Done/<folder>/<name>.<ext>
```
Runs `docgen.ps1` via `pwsh` (same CLI/spec/verification as `docgen.cmd`). Render: LibreOffice headless→PDF→`pdftoppm` PNGs if installed (`.pptx` pixel diff); `.docx`/`.xlsx` structural+PDF page count as Windows. No renderer→`verify` returns `error`, never false pass.

**Limits:** no Windows Task Scheduler, `SetThreadExecutionState`, COM Office, `SendKeys`/Copilot auto-paste, hidden VBS. Cron skips missed ticks while Pi off; `@reboot` scans after boot; maintenance catch-up handles overdue audits. Tested rpi4/pwsh 7.7.1; validate on real Pi (`TaskPilot-Linux.sh`, `-Status`).
