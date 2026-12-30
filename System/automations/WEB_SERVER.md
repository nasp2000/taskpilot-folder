# TaskPilot web server (index.html on the local network) + boot start

`System/scripts/TaskPilot-Web.ps1` serves the live `index.html` on **`http://<this-PC-IP>:8098/`** so the board can be opened from other devices on the same network (phone, laptop, another PC), in the same spirit as the Tarefas web page. It is native PowerShell (built-in Windows PowerShell 5.1 on Windows, PowerShell 7 on Raspberry Pi/Linux), binds `0.0.0.0` with a `TcpListener`, needs **no admin** and no extra packages.

## What it does

- `GET /` or `/index.html` — the current `index.html` with a small network-mode marker injected; edits made in the browser are saved back to `index.html` on the server (snapshot + `base` conflict check, same contract as the local loopback bridge). The marker hides local-only `Run now` / `Change` controls and disables scheduler changes from network clients.
- `GET /healthz` — `{ok:true,service:"TaskPilot-Web",port:8098}` (requires auth like every route).
- `GET /api/ping` — `{ok:true,bridge:"TaskPilot-Web",network:true,port,windows}`.
- `GET /api/block` and `POST /api/save` — task block + save (require `X-TaskPilot: 1`), snapshots go to `System/Archive/index-snapshots/`.
- No `/api/run`, `/api/schedule` or arbitrary file access are exposed on the network server.
- **Authentication is mandatory:** the server refuses to start without `TASKPILOT_WEB_USER` and a password/hash. Every page/API/health request requires HTTP Basic auth (`401` + `WWW-Authenticate` otherwise). The user/password are set in **Copilot settings → Web page user / Web page password** (required when the checkbox is on) or via installer `-WebUser <user> -WebPass <password>`; only the **SHA-256 hash** of `user:password` is stored (`taskpilot-web.env` with mode 600 on Linux, task arguments on Windows), never the plaintext. Supporting `TASKPILOT_WEB_USER` + `TASKPILOT_WEB_PASS`/`TASKPILOT_WEB_PASS_HASH` is for manual starts.
- If no credentials are configured, nothing listens; `-Web`/`-WebOnly -Web` report `WebError` and do not install the service.

## Boot start (installed by the scheduler installer)

Installing/updating the schedule with `-Web -WebUser <u> -WebPass <p>` (or the **Start the web page at boot** checkbox + user/password fields in `index.html` → Copilot settings) registers the web server for boot:

- **Windows:** hidden per-user Task Scheduler task `TaskPilot-Web` (`wscript.exe` → `Run-Hidden.vbs` → `powershell.exe -WindowStyle Hidden -File TaskPilot-Web.ps1 -Root <root> -Port 8098`), triggers `BootTrigger` (15 s delay) + `LogonTrigger`, `ExecutionTimeLimit PT0S`, restarted on install. Uncheck removes/ends the task (`-NoWeb`).
- **Raspberry Pi / Linux:** systemd **user** service `~/.config/systemd/user/taskpilot-web.service` (`Restart=always`, `WantedBy=default.target`, enabled + restarted immediately; installer also checks/enables user lingering so it starts at boot). `-NoWeb` disables/removes the unit.

```bat
:: Windows (also done from the page checkbox)
System\scripts\Install-TaskPilotScheduler.ps1 -Root C:\path\TaskPilot -EveryMinutes 30 -Web -WebUser admin -WebPass "change-me"
:: remove only the web service
System\scripts\Install-TaskPilotScheduler.ps1 -Root C:\path\TaskPilot -NoWeb
```
```bash
# Linux / Raspberry Pi (pwsh 7; set TASKPILOT_PWSH if it is not in PATH)
pwsh -NoProfile -File System/scripts/Install-TaskPilotScheduler.ps1 -Root "$PWD" -EveryMinutes 30 -Web -WebUser admin -WebPass "change-me"
pwsh -NoProfile -File System/scripts/Install-TaskPilotScheduler.ps1 -Root "$PWD" -NoWeb
```

The installer also reports `WebInstalled=true/false` and `WebPort=` in `-Status` (the page shows `web page on port 8098` in the bridge status line when installed).

## Network / firewall notes

- Port **8098** (change with `-WebPort`; table links use the same port).
- On Raspberry Pi OS there is normally no active firewall; access from LAN works immediately (`http://<pi-ip>:8098/`).
- On Windows the first listen may trigger the Windows Firewall prompt for `powershell.exe`/`wscript.exe`; allow it on the Private network (or ask IT to allow TCP 8098 inbound). Without that rule, `http://127.0.0.1:8098/` works on the PC but other devices are blocked. No admin is needed to run the server itself; changing the firewall may need admin.
- Stop/remove: `-NoWeb` (see above); manual run for debugging: `powershell.exe -NoProfile -File System\scripts\TaskPilot-Web.ps1 -Root <root> -Port 8098` (or `pwsh` on Linux/RPi); optional `-BindAddress 127.0.0.1` restricts it to loopback.
- The loopback editing bridge (`TaskPilot-Bridge.ps1`, port 47800) remains local-only and is still the place where schedule/`Run now` controls live.
