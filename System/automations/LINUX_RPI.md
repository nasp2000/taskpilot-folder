# TaskPilot on Raspberry Pi / Linux (PowerShell 7 + cron)

TaskPilot runs the same board, watcher, checkpoints, ledger, archive, maintenance and `docgen` on Raspberry Pi OS / Linux with **PowerShell 7 (`pwsh`)** and the user's own **crontab** (no admin needed for the schedule). Windows uses the same scripts with built-in Windows PowerShell 5.1 and Task Scheduler; see `WINDOWS_WATCHER.md`.

## Requirements

- **PowerShell 7**: install it (`pwsh` in `PATH`) or put a portable build at `System/Software/pwsh/pwsh`. Override the path with `TASKPILOT_PWSH=/path/to/pwsh` if needed.
- **cron**: `crontab` available (standard on Raspberry Pi OS; `cron` service running). Per-user crontab only — no root, no service files.
- Boot web server (optional, off by default; enable with the page checkbox **Start the web page at boot** and a required username/password, or `-Web -WebUser ... -WebPass ...`): systemd **user** manager + lingering (`loginctl enable-linger $USER`; on this Pi already enabled) for `~/.config/systemd/user/taskpilot-web.service`. The server itself is native PowerShell and needs no packages and never starts without Basic auth; see `WEB_SERVER.md`.
- Optional for `docgen` rendering on Linux/RPi: **LibreOffice** (`soffice`/`libreoffice`) + poppler (`pdftoppm`). Office COM (`Render-Office.ps1`) is Windows-only.

## Start the board (bridge + auto-save)

```bash
System/scripts/TaskPilot.sh              # starts the hidden bridge in the background, opens http://127.0.0.1:47800/
System/scripts/TaskPilot.sh -NoBrowser   # headless/RPi without a desktop browser
```

Same bridge API as Windows (`/api/ping`, `/api/save`, `/api/status`, `/api/schedule`, `/api/run`). On the page, **Copilot settings → Change → Save settings** calls the installer; on Linux it writes cron entries. `Run now` works headless (watcher gets `-NoOpen`).

## Network web page + boot start

The **Start the web page at boot (accessible on the local network)** setting adds `TaskPilot-Web.ps1` as a systemd user service (`taskpilot-web.service`, `Restart=always`, `WantedBy=default.target`) serving `http://<pi-ip>:8098/` with live edits saved back to `index.html` (snapshot + conflict check). **HTTP Basic auth is mandatory**: set user + password in the page settings or `-WebUser <u> -WebPass <p>`; the service is not created/started without them, and only the SHA-256 hash is stored in a private env file (`~/.config/taskpilot-web.env`, mode 600). CLI: `pwsh -NoProfile -File System/scripts/Install-TaskPilotScheduler.ps1 -Root "$PWD" -WebOnly -Web -WebUser admin -WebPass "change-me"`; remove with `-NoWeb`; status shows `WebInstalled=`/`WebPort=`. See `WEB_SERVER.md` for endpoints, firewall/port and security notes.

## Schedule (30 min default)

```bash
pwsh -NoProfile -File System/scripts/Install-TaskPilotScheduler.ps1 -Root "$PWD" -EveryMinutes 30
pwsh -NoProfile -File System/scripts/Install-TaskPilotScheduler.ps1 -Root "$PWD" -Status
pwsh -NoProfile -File System/scripts/Install-TaskPilotScheduler.ps1 -Root "$PWD" -Remove
pwsh -NoProfile -File System/scripts/Install-TaskPilotScheduler.ps1 -Root "$PWD" -DryRun   # preview only
```

- Installs two tagged crontab lines (`# taskpilot:TaskPilot-Watch`): `@reboot ...` and the periodic line. The watcher command is `<pwsh> -NoProfile -File System/scripts/TaskPilot-Watch.ps1 -Root <root> -Once -NoOpen >/dev/null 2>&1`. `-NoOpen` is intentional on RPi (no Windows Copilot desktop; Flow webhook/clipboard/prompt file are used instead of opening a browser). The tag is how `-Status`/`-Remove` find and update only TaskPilot's entries; other crontab jobs are preserved.
- Intervals that cron can express (`1,2,3,4,5,6,10,12,15,20,30` min, 60 min, multiples of hours dividing 24 h, 1440) use direct cron lines. Other values (e.g. 25 min) write a minute cron line calling `System/scripts/TaskPilot-Watch-Linux.sh` which throttles to the requested interval using `System/state/cron-watch-last-TaskPilot-Watch`.
- `-Remove -DryRun`/`-DryRun` print the Windows task XML preview as well; real operations on Linux only touch the tagged cron lines.
- **Keep-awake is Windows-only** (`SetThreadExecutionState`); on Linux `-Awake` is a clear no-op. Disable desktop blanking/sleep in Raspberry Pi OS settings if the screen must stay on.
- Schedule windows (`settings.schedule.mode`/`start`/`end`), the 15-min Work settle rule, stale recovery, retries, checkpoints and maintenance are enforced by the watcher itself in every cron scan.

## Watcher trigger on RPi

- Cron runs `TaskPilot-Watch.ps1 -Once -NoOpen`: it scans tasks/work/Example/skills, writes `System/state/last-trigger-prompt.txt`, `System/state/watch-state.json` and `System/logs/watch.log`.
- For cloud/API triggering set `TASKPILOT_FLOW_URL` in the environment of the cron job (or pass `-FlowUrl` manually) — the watcher POSTs the prompt to that URL (`lastMode=flow-webhook`). Without a webhook it uses the clipboard if available (`xclip`/`wl-copy`) and still saves the prompt file; auto-paste into a Windows Copilot window is Windows-only.
- Manual scan: `pwsh -NoProfile -File System/scripts/TaskPilot-Watch.ps1 -Root "$PWD" -Once -NoOpen`; dry-run adds `-DryRun`; `-RunNow` bypasses closed schedule/settle/cooldown like the **Run now** button.

## Deterministic documents (`docgen`) on RPi

```bash
System/scripts/docgen.sh learn --example-dir Work/<folder>/Example --spec-out System/instructions/<folder>/docgen-spec.json
System/scripts/docgen.sh run   --spec System/instructions/<folder>/docgen-spec.json --work-dir Work/<folder> --out Done/<folder>/<name>.<ext>
```

`docgen.sh` launches `docgen.ps1` with `pwsh` (same CLI/spec/verification as `docgen.cmd` on Windows). On Linux the render step uses LibreOffice headless → PDF → `pdftoppm` PNGs if installed (`.pptx` masked pixel diff); `.docx`/`.xlsx` structural + PDF page count as on Windows. Without a renderer `verify` returns `error` (never false pass).

## Limits

- No Windows Task Scheduler, `SetThreadExecutionState`, COM Office, `SendKeys`/Copilot auto-paste, or hidden VBS on Linux. Everything else (board/bridge/auto-save, watcher gates/prompts, checkpoints/ledger/archive/maintenance, docgen) is shared.
- Cron does not run missed ticks while the Pi is off; the `@reboot` line scans shortly after boot and `StartWhenAvailable`-equivalent catch-up is not available. Maintenance catch-up handles overdue weekly audits on the next scan.
- Tested on rpi4 (Linux) with pwsh 7.7.1 using a sandboxed `crontab`; validate on your real Pi desktop/browser once (`TaskPilot.sh`, then `-Status`).
