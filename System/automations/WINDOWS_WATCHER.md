# Local automation — Windows (Task Scheduler) and Raspberry Pi/Linux (cron), no admin, no Power Automate

> **Raspberry Pi / Linux:** the same watcher/bridge/installer run with PowerShell 7 + per-user cron; see `System/automations/LINUX_RPI.md`. This page documents the Windows path; `TaskPilot-Bridge.ps1` and `Install-TaskPilotScheduler.ps1` support both.

Everything here runs in your own Windows user session with **built-in Windows PowerShell 5.1** and needs no admin rights, no service and no cloud flow. The local pieces are:

| File | Role |
|---|---|
| `System\scripts\TaskPilot.vbs` | **Start here.** Hidden launcher: starts the local bridge and opens the board in your browser. No console window. |
| `System\scripts\TaskPilot.cmd` | Same thing via cmd (brief console flash; use `TaskPilot.vbs` for fully hidden). |
| `System\scripts\TaskPilot-Bridge.ps1` | Loopback bridge `http://127.0.0.1:47800/`: serves `index.html`, saves it directly (with snapshot + conflict check), applies Task Scheduler tasks from the page, and runs the watcher immediately for the **Run now** button. |
| `System\scripts\Install-TaskPilotScheduler.ps1` | Creates/updates/removes the per-user Task Scheduler tasks `TaskPilot-Watch` and `TaskPilot-Awake` on Windows (Startup-folder fallback), or the tagged per-user cron entries on Linux/Raspberry Pi (`TaskPilot-Watch-Linux.sh` helper for non-cron-divisor intervals). Called automatically by `index.html` through the bridge. |
| `System\scripts\TaskPilot-Watch.ps1` | Detector: checks tasks, `Work/` vs ledger, `Example/` vs folder skills, schedule, maintenance; builds the prompt and triggers Copilot automatically. |
| `System\scripts\TaskPilot-Awake.ps1` | Keep-awake: tiny invisible mouse nudge while idle so the PC does not sleep or turn the display off. |
| `System\scripts\Run-Hidden.vbs` | Runs the scheduled commands with no console window (`wscript.exe` window style 0). |
| `System\scripts\Maintain-TaskPilot.ps1` | Housekeeping: rotates logs, moves old snapshots, warns on sizes/JSON. |

## Quick start (recommended)

1. Double-click `System\scripts\TaskPilot.vbs` (hidden, no console). The bridge starts and opens `http://127.0.0.1:47800/` in Edge/Chrome. If the bridge is already running, launching it again just opens the page.
2. On the page, open **Copilot settings → Change**. The three automation options are on by default:
   - **Set up the schedule from this page (no admin)** — installs/updates `TaskPilot-Watch` with the repetition from **Check for work every** (Task Scheduler on Windows, cron on Raspberry Pi/Linux).
   - **Keep this PC awake (invisible mouse nudge while idle)** — installs `TaskPilot-Awake`.
   - **Open Copilot and paste/send the prompt automatically** — stored in `settings.automation.autoPaste`; the watcher pastes and presses Enter.
3. Click **Save settings**. The page saves `index.html` through the bridge and calls `Install-TaskPilotScheduler.ps1` automatically: it creates/updates both tasks (or removes them if unchecked). Changing the interval/check boxes is applied immediately; the status line in the dialog shows the installed tasks and last trigger.
4. Auto-save works immediately in the bridge page (no file picker): every edit writes `index.html` directly after ~0.6 s, saves a copy to `System/Archive/index-snapshots/` first, and blocks with *file changed — click Reload* if Copilot/an external writer changed the file. The single-tab lock still applies.
5. **Test immediately with Run now** (top settings card): saves pending page edits if needed, then runs `TaskPilot-Watch.ps1 -Once -RunNow` hidden through the bridge. It bypasses the 30-min Task Scheduler wait, a **closed schedule window**, the **15-min file settle wait** (new/just-edited Work files are picked up at once) and the duplicate-trigger **cooldown**. The toast reports `triggered via copilot-auto-paste`, `no pending work`, or locked/error; the watcher's `-RunNow` trigger line is noted in the prompt and `watch.log` gets the normal trigger entry. It needs the local bridge (`TaskPilot.vbs`); plain file:// `index.html` tell you to open `TaskPilot.vbs`.

Task Scheduler tasks created (per-user, `RunLevel=LeastPrivilege`, `LogonType=InteractiveToken`, no stored password, no admin):

- **`TaskPilot-Watch`** — **TimeTrigger with `StartBoundary` = install time + `everyMinutes`** and indefinite 24/7 repetition every `everyMinutes` minutes (default 30, no end time/duration; `NextRunTime` is populated immediately and it fires without needing a new logon — a plain LogonTrigger stayed dormant when registered mid-session), `StartWhenAvailable` (catches up after the PC was off/asleep), action:
  `wscript.exe //Nologo "…\System\scripts\Run-Hidden.vbs" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "…\System\scripts\TaskPilot-Watch.ps1" -Once`
  (runs hidden, one scan per trigger; the watcher itself enforces the schedule window, 15-min settle rule, cooldown and maintenance).
- **`TaskPilot-Awake`** — logon trigger, hidden forever:
  `wscript.exe //Nologo "…\System\scripts\Run-Hidden.vbs" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "…\System\scripts\TaskPilot-Awake.ps1"`

The bridge is loopback-only and accepts state-changing `/api/*` calls only with the `X-TaskPilot: 1` header (no CORS headers), so other websites cannot drive it. It never touches `Work/`, `Done/`, the ledger or the database.

If Task Scheduler refuses to create a task (company policy), the installer falls back to a **Startup-folder shortcut** (`%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\TaskPilot-Watch.lnk` / `TaskPilot-Awake.lnk`) that runs the same hidden `wscript` command (watcher in loop mode). The status line shows `watcher in Startup` / `keep-awake in Startup`.

## What the watcher does

- Reads `index.html` JSON (settings + tasks) with no browser open.
- Checks the open/closed **schedule** (local time, overnight windows supported).
- Lists runnable tasks (respecting `notBefore`, `retryAfter`): NEW/REOPEN; STARTED only if `claimedAt` is stale; IN_PROGRESS only if `checkpointReady: true` or `claimedAt` is stale (a fresh active run is skipped — no overlapping runs).
- Lists `Work/` files (excluding `Example/`, `request.*`, temp/lock files) vs `System/state/work-ledger.json` → pending/changed files; a Work file only becomes pending **15 minutes after it appeared or was last modified** (newest of creation/modified; later edits restart the wait). Young files are counted as settling and not started yet (`waiting for N Work file(s) to settle (15 min in Work)`).
- Checks `Work/<folder>/Example/` vs `System/instructions/<folder>/learning.json` + `instructions.md` (own skill per folder): computes `sha256` of every example file and lists **LEARN FIRST** with the changed file(s) (`+` new, `~` changed, `-` removed) or missing skill/state; empty Example placeholders with no learning state are ignored. Tasks/files in a folder with pending learning are flagged `LEARN FIRST (folder skill pending)`.
- Checks `settings.maintenance` (day/time, 7-day catch-up) vs `System/state/maintenance-state.json` → weekly maintenance audit due; runs `Maintain-TaskPilot.ps1` first when due.
- Computes `sha256` of each Work file as the preferred ledger fingerprint (falls back to Size/Modified when a ledger entry has no hash).
- Builds the prompt (LEARN FIRST section, task fields/checkpoints/images/tools, Work files, maintenance note, AGENT.md reminders) and triggers Copilot (see below).
- Avoids duplicate triggers: the pending signature is stored in `System/state/watch-state.json`; the same signature is re-sent only after the cooldown (`staleMinutes` or `-MinRetriggerMinutes`).
- Writes only `System/state/last-trigger-prompt.txt`, `System/state/watch-state.json`, `System/logs/watch.log` (plus `Maintain-TaskPilot.ps1` housekeeping when maintenance is due and the automatic `Done/<folder>/T<n>.handover.md` sidecars for `DONE` tasks; `-DryRun` writes nothing). It never writes `index.html`, `Work/`, the ledger or the database.

## How the prompt reaches Copilot (automatic)

With no `-FlowUrl` set, the watcher triggers Copilot locally:

1. Copies the prompt to the clipboard.
2. Opens `-CopilotUrl` (default `https://m365.cloud.microsoft/chat`) in the default browser.
3. **Auto-paste (default on Windows, when the session is unlocked):** looks for an existing visible browser window whose title matches `Copilot` / `m365.cloud.microsoft` / `Microsoft 365`; if found it brings it forward and reloads the chat URL there with Ctrl+L (reusing the tab, no tab pile-up), otherwise it opens `-CopilotUrl` and waits up to `-AutoPasteWaitSeconds` (default 45 s) for that window. After a short human-like load wait (`-AutoPasteDelaySeconds`, default 3 s + up to 1.5 s random), it presses Ctrl+V, waits 0.6 s, presses Enter and then returns focus to the window that was previously in front. `watch-state.json` records `lastMode: "copilot-auto-paste"`.
4. If auto-paste cannot find the window (locked screen, browser starting slowly, custom title), the prompt stays in the clipboard (and in `System/state/last-trigger-prompt.txt`), `watch.log` gets a warning and `lastMode` is `clipboard+browser` — paste it manually.

Disable automatic paste with **Copilot settings → Open Copilot and paste/send the prompt automatically** (writes `settings.automation.autoPaste: false`) or `-NoAutoPaste`. `-NoOpen` only copies to the clipboard. `-FlowUrl "https://…"` (or env `TASKPILOT_FLOW_URL`) still POSTs `{"prompt":"...","source":"taskpilot-windows-watcher","generatedAt":"..."}` to an HTTP endpoint instead (copilot studio/agent/webhook) — Power Automate is optional.

**Locked session (`Win+L`):** before touching clipboard/browser the watcher checks whether the input desktop is the secure desktop (`TaskPilotSessionState.IsLocked`). If locked it still runs the scan, housekeeping/maintenance and writes `System/state/last-trigger-prompt.txt`, logs `session locked; prompt saved, waiting for unlock`, does **not** advance `lastTriggerAt`/cooldown and skips the browser/paste — so the first 30-min tick after unlocking triggers Copilot with the queued prompt. `-FlowUrl` is unaffected by lock (it runs before the lock check). `-NoOpen` also pauses while locked (nothing to paste into until unlock). **Limits of auto-paste:** it needs an unlocked, interactive desktop and a free clipboard; it brings the browser to the foreground when it triggers (if a user is typing exactly then, keys could go to the wrong window).

## Keep-awake (no sleep / no display idle)

`TaskPilot-Awake.ps1` runs hidden from the `TaskPilot-Awake` logon task. Every `-IntervalSeconds` (default 50 s) it calls `SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED)` so Windows holds off sleep and display-off, then checks `GetLastInputInfo`; only when the session is unlocked and the user has been idle for at least `-IdleSeconds` (default 30 s) it moves the mouse pointer 1 px right and 1 px back (~50 ms, imperceptible). That input resets the Windows idle timers as well. When the user is active it only holds the execution state; when the session is locked the 1 px nudge is skipped (it cannot reach the secure desktop) but the execution-state keep-awake remains, so the PC stays awake while locked (display may still be turned off by lock policy). It cannot unlock `Win+L` or override a company lock policy. Single instance (`Local\TaskPilotAwake`).

Test: `powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\TaskPilot-Awake.ps1 -DryRun` (or `-Once` on Windows to nudge once if idle).

Limits: it only resets idle timers; it cannot override a screensaver/lock policy that requires a password, a laptop lid close, battery critical shutdown, or an IT-enforced sleep setting. The screen may still lock by policy after inactivity even if it does not sleep. If the PC is already asleep, the task does not wake it (`WakeToRun` is off).

## Manual commands (testing / fallback)

```
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\...\TaskPilot\System\scripts\TaskPilot-Watch.ps1" -Once -DryRun
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\...\TaskPilot\System\scripts\TaskPilot-Watch.ps1" -Once
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\...\TaskPilot\System\scripts\TaskPilot-Watch.ps1" -Once -RunNow
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\...\TaskPilot\System\scripts\Install-TaskPilotScheduler.ps1 -DryRun
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\...\TaskPilot\System\scripts\Install-TaskPilotScheduler.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\...\TaskPilot\System\scripts\Install-TaskPilotScheduler.ps1 -Awake
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\...\TaskPilot\System\scripts\Install-TaskPilotScheduler.ps1 -Status
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\...\TaskPilot\System\scripts\Install-TaskPilotScheduler.ps1 -Remove
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\...\TaskPilot\System\scripts\Install-TaskPilotScheduler.ps1 -Remove -Awake
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\...\TaskPilot\System\scripts\TaskPilot-Bridge.ps1 -Port 47800
```

- `-Once`: one scan then exit (Task Scheduler uses this). Without `-Once` the watcher loops every `everyMinutes` (manual console / Startup fallback); one instance per user session (`Local\TaskPilotWatch`).
- `-DryRun`: print what it found and the prompt; do not POST/copy/open/update state (housekeeping runs with `-DryRun` too).
- `-RunNow`: manual run override (used by the **Run now** button): ignores a closed schedule window, the 15-min Work settle wait and the duplicate-trigger cooldown; still pauses for a locked session and follows the normal auto-paste/Flow/lock rules. A scan mutex (`Local\TaskPilotWatchScan`) skips overlapping scans instead of pasting twice.
- `-NoAutoPaste`, `-NoOpen`, `-FlowUrl`, `-CopilotUrl`, `-Root`, `-MinRetriggerMinutes`: overrides as described above.
- `Install-TaskPilotScheduler.ps1 -Startup`: create only the Startup shortcut instead of Task Scheduler (also automatic fallback when Task Scheduler refuses).
- The bridge can also be run manually; `-NoBrowser` avoids opening a browser, `-SchedulerDryRun` passes `-DryRun` to the installer (preview/tests). `POST /api/run` runs the watcher now and returns its output + watchState. Default port `47800`; only `127.0.0.1` is bound.

## Optional background without `index.html` open

Once installed, the Task Scheduler tasks do all the work with the page closed and the bridge not running (the watcher reads `index.html` directly). You only need `TaskPilot.vbs` when you want the visual board or to change settings. If you prefer no Task Scheduler at all, put a shortcut to `wscript.exe` with `//Nologo "…\System\scripts\Run-Hidden.vbs" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "…\System\scripts\TaskPilot-Watch.ps1"` in `shell:startup` (the watcher loops), and similarly for `TaskPilot-Awake.ps1`.

## Power Automate / other triggers

- **Local (this doc):** no admin, no Power Automate licence/connector, works on the synced OneDrive folder; Task Scheduler + hidden bridge + auto-paste + keep-awake cover the whole local loop.
- **Power Automate Flow A/B:** cloud, works when the PC is off, needs maker/connector + Copilot Credits for the agent call; see `POWER_AUTOMATE.md`.
- **Both:** possible; keep the same `everyMinutes` and do not fire the same call at the same moment. Keep `parallelism: 1` and the agent's claim/checkpoint protocol protects state. Let one detector own the fingerprint metadata (the local watcher supplies local `Size`/`Modified`/`sha256`; Flow supplies its own).
- **Own HTTP endpoint / Copilot Studio:** set `-FlowUrl` or `TASKPILOT_FLOW_URL` to a Power Automate HTTP trigger, Copilot Studio/agent endpoint or local proxy accepting `{ "prompt": "string", "source": "string", "generatedAt": "string" }`. The watcher POSTs the prompt; no clipboard/browser needed.

## Requirements and limits

- Windows PowerShell 5.1+ (built into Windows 8/10/11). No modules to install, no admin, no execution-policy change (use `-ExecutionPolicy Bypass` in the `.vbs`/scheduler command).
- The PC must be on, the user session unlocked (for auto-paste and mouse nudge) and the OneDrive folder synced for files to be seen.
- The watcher only **detects and wakes**; it cannot work a task by itself. Copilot does the work and writes state/ledger/archive/DB/log.
- The loop reads `everyMinutes` at the start of each sleep interval and the schedule at each scan. With Task Scheduler, changing **Check for work every** re-registers the task through the bridge (or `Install-TaskPilotScheduler.ps1`).
- Test first with `-Once -DryRun` and `Install-TaskPilotScheduler.ps1 -DryRun -Status` before relying on it. `watch.log` records triggers, cooldowns and errors.
- Syntax follows Windows PowerShell 5.1. The watcher/housekeeping/scheduler/bridge APIs are also tested on Linux with PowerShell 7.7.1 (rpi4; see `LINUX_RPI.md`), and the scheduler was validated on Windows 11 with PowerShell 5.1; Windows tenant UI-automation validation (Task Scheduler creation, auto-paste window focus, mouse nudge) is still required on the real PC — record it in `System/setup-status.md`.
