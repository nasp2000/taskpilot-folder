# TaskPilot web server (System/index.html on local network) + boot start

`System/scripts/TaskPilot-Web.ps1` serves live `System/index.html` at **`http://<this-PC-IP>:8098/`** for LAN devices. Native PowerShell (5.1 Windows, 7 RPi/Linux), binds `0.0.0.0` via `TcpListener`, **no admin**, no packages.

**Routes:** `GET /`/`/index.html` page with network marker (hides local `Run now`/`Change`), saves with snapshot+`base` conflict check. `GET /healthz` `{ok:true,service:"TaskPilot-Web",port:8098}`; `GET /api/ping` `{ok:true,bridge:"TaskPilot-Web",network:true,port,windows}`; `GET /api/block`, `POST /api/save` (`X-TaskPilot: 1`; snapshots `System/Archive/index-snapshots/`). No `/api/run`, `/api/schedule`, arbitrary files.

**First-use user/password:** starts open when user and password are both empty (local network setup), then requires **HTTP Basic auth** once both are set; bad/missing credentials→`401`+`WWW-Authenticate`. Set **Copilot settings → Web page user / Web page password** or `-WebUser <user> -WebPass <password>`; only **SHA-256 hash** of `user:password` stored (`taskpilot-web.env` mode 600 Linux, task arguments Windows), never plaintext. `TASKPILOT_WEB_USER`+`TASKPILOT_WEB_PASS`/`TASKPILOT_WEB_PASS_HASH` manual starts. Incomplete pair→error.

**Boot start** via `-Web -WebUser <u> -WebPass <p>` or **Start the web page at boot** + credentials in `System/index.html` → Copilot settings:
- **Windows:** hidden per-user task `TaskPilot-Web` (`wscript.exe`→`Run-Hidden.vbs`→`powershell.exe -WindowStyle Hidden -File TaskPilot-Web.ps1 -Root <root> -Port 8098`); `BootTrigger` (15 s delay)+`LogonTrigger`; `ExecutionTimeLimit PT0S`; restarted on install; `-NoWeb`/uncheck removes.
- **RPi/Linux:** systemd user unit `~/.config/systemd/user/taskpilot-web.service` (`Restart=always`, `WantedBy=default.target`), enabled+restarted; lingering enabled; `-NoWeb` disables/removes.

```bat
System\scripts\Install-TaskPilotScheduler.ps1 -Root C:\path\TaskPilot -EveryMinutes 30 -Web -WebUser admin -WebPass "change-me"
System\scripts\Install-TaskPilotScheduler.ps1 -Root C:\path\TaskPilot -NoWeb
```
```bash
pwsh -NoProfile -File System/scripts/Install-TaskPilotScheduler.ps1 -Root "$PWD" -EveryMinutes 30 -Web -WebUser admin -WebPass "change-me"
pwsh -NoProfile -File System/scripts/Install-TaskPilotScheduler.ps1 -Root "$PWD" -NoWeb
```
`-Status` → `WebInstalled=true/false`/`WebPort=` (page shows `web page on port 8098`).

**Firewall:** port **8098** (`-WebPort`; table links same); RPi OS usually no active firewall. Windows first listen may prompt Firewall for `powershell.exe`/`wscript.exe`; allow Private network (or IT allow TCP 8098 inbound); else `http://127.0.0.1:8098/` local only. No admin for server; firewall change may need admin. Debug: `powershell.exe -NoProfile -File System\scripts\TaskPilot-Web.ps1 -Root <root> -Port 8098` (`pwsh` Linux/RPi); `-BindAddress 127.0.0.1` loopback only. Loopback bridge (`TaskPilot-Bridge.ps1`, port 47800) stays local with schedule/`Run now`.