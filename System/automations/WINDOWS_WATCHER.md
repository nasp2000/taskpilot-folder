# Local automation — Windows (Task Scheduler) and Raspberry Pi/Linux (cron), no admin, native scripts only

> **RPi/Linux:** same watcher/bridge/installer with PowerShell 7+cron — `LINUX_RPI.md`. `TaskPilot-Bridge.ps1`/`Install-TaskPilotScheduler.ps1` support both.

Windows session, **PowerShell 5.1**, no admin/service/cloud flow.

| `System\scripts\` | Role |
|---|---|
| `TaskPilot-Windows.vbs` | **Start here.** Hidden launcher: bridge+board. `TaskPilot.cmd` same via cmd. |
| `TaskPilot-Bridge.ps1` | Loopback `http://127.0.0.1:47800/`: serves/saves `System/index.html` (snapshot+conflict check), applies tasks, **Run now**. |
| `Install-TaskPilotScheduler.ps1` | Per-user `TaskPilot-Watch`/`TaskPilot-Awake` create/update/remove (Startup fallback) or tagged cron on Linux/RPi (`TaskPilot-Watch-Linux.sh` for non-cron intervals); called by `System/index.html` via bridge. |
| `TaskPilot-Watch.ps1` | Detector: tasks, `Work/` vs ledger, `Example/` vs skills, schedule, maintenance; builds prompt/triggers Copilot. |
| `TaskPilot-Awake.ps1` | Keep-awake: invisible idle mouse nudge. |
| `Run-Hidden.vbs` | Scheduled commands hidden (`wscript.exe` style 0). `Maintain-TaskPilot.ps1`: log rotation, old snapshots, size/JSON warnings. |

## Quick start
1. Double-click `System\scripts\TaskPilot.vbs` → bridge starts; opens `http://127.0.0.1:47800/` (Edge/Chrome).
2. **Copilot settings → Change** (default on): **Set up the schedule from this page (no admin)** installs/updates `TaskPilot-Watch` at **Check for work every** (Task Scheduler/cron); **Start the web page at boot (accessible on the local network)** installs `TaskPilot-Web` (user/password set on first use, then HTTP Basic auth with SHA-256 hash only; `WEB_SERVER.md`); **Open Copilot and paste/send the prompt automatically** (`settings.automation.autoPaste`).
3. **Save settings**: saves `System/index.html` via bridge, calls installer (create/update tasks or remove unchecked); interval/check immediate; status tasks+last trigger.
4. Auto-save: edits write `System/index.html` after ~0.6 s, pre-copy `System/Archive/index-snapshots/`; merges external board changes into the open page/save (409 retries with latest page); single-tab lock.
5. **Run now**: saves edits, runs `TaskPilot-Watch.ps1 -Once -RunNow` hidden via bridge; bypasses 30-min wait, **closed schedule**, **15-min settle**, duplicate **cooldown**. Toast `triggered via copilot-auto-paste`/`no pending work`/locked/error; `-RunNow` in prompt; `watch.log` trigger. Needs `TaskPilot-Windows.vbs`.

## Installed tasks
- **`TaskPilot-Watch`** — **TimeTrigger `StartBoundary`=install time+`everyMinutes`**, indefinite 24/7 repetition every `everyMinutes` (default 20, min 15; `NextRunTime` immediate, no logon needed; LogonTrigger stayed dormant mid-session), `StartWhenAvailable` (catch-up):
  `wscript.exe //Nologo "…\System\scripts\Run-Hidden.vbs" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "…\System\scripts\TaskPilot-Watch.ps1" -Once`
- **`TaskPilot-Awake`** — logon trigger:
  `wscript.exe //Nologo "…\System\scripts\Run-Hidden.vbs" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "…\System\scripts\TaskPilot-Awake.ps1"`
- Bridge loopback-only; state-changing `/api/*` need `X-TaskPilot: 1`; never touches `Work/`/`Done/`/ledger/DB. Task Scheduler refused → Startup shortcuts `%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\TaskPilot-Watch.lnk`/`TaskPilot-Awake.lnk` (same hidden `wscript`, watcher loops); status `watcher in Startup`/`keep-awake in Startup`.

## Watcher / prompt
- Reads `System/index.html` JSON (settings/tasks), no browser; checks schedule (local, overnight).
- `Work/` (excl. `Example/`, `request.*`, temp/lock) vs `System/state/work-ledger.json` → pending/changed only **15 min after appeared/last modified** (latest; edits restart wait); young files `waiting for N Work file(s) to settle (15 min in Work)`.
- `Work/<folder>/Example/` vs `System/instructions/<folder>/learning.json`+`instructions.md` (`sha256`): **LEARN FIRST**+changed (`+` new, `~` changed, `-` removed) or missing state/skill; empty placeholders ignored; pending folders `LEARN FIRST (folder skill pending)`.
- `settings.maintenance` vs `System/state/maintenance-state.json` → audit due; runs `Maintain-TaskPilot.ps1` automatically (rotations, deterministic audit report/INDEX/state/log; no LLM prompt).
- Drop-ins: watcher creates deterministic board tasks for settled `Work/` inputs after 15 min, links/updates `work-ledger.json`, and manages `.taskpilot-done` sidecar markers; originals stay in `Work/` untouched (only the user deletes them).
- Deterministic (no LLM): creates settled drop-in tasks in `System/index.html`, links/updates `System/state/work-ledger.json` and snapshots it. Also writes `System/state/last-trigger-prompt.txt`, `System/state/watch-state.json`, `System/logs/watch.log` (+ housekeeping when due + `Done/<folder>/T<n>.handover.md` for `DONE`; `-DryRun` nothing); never edits `Work/` or Done inputs/DB.
- No `-FlowUrl`: copy prompt to clipboard; open `-CopilotUrl` (default `https://m365.cloud.microsoft/chat`). **Auto-paste (default, unlocked):** find browser `Copilot`/`m365.cloud.microsoft`/`Microsoft 365`; bring forward+reload URL via Ctrl+L (reuse tab) else open+wait `-AutoPasteWaitSeconds` (45 s); wait `-AutoPasteDelaySeconds` (3 s+0–1.5 s random); Ctrl+V, 0.6 s, Enter, restore focus; `watch-state.json` `lastMode:"copilot-auto-paste"`. Not found → clipboard+`last-trigger-prompt.txt`, `watch.log` warns, `lastMode:"clipboard+browser"`.
- Disable: **Copilot settings → Open Copilot and paste/send the prompt automatically** (`settings.automation.autoPaste:false`) or `-NoAutoPaste`. `-NoOpen` clipboard only. `-FlowUrl "https://…"`/`TASKPILOT_FLOW_URL` POSTs `{"prompt":"...","source":"taskpilot-windows-watcher","generatedAt":"..."}`.
- **Locked (`Win+L`):** `TaskPilotSessionState.IsLocked`; still scans/housekeeping/maintenance, writes `last-trigger-prompt.txt`, logs `session locked; prompt saved, waiting for unlock`, no `lastTriggerAt`/cooldown advance, skips browser/paste; first tick after unlock triggers queued prompt. `-FlowUrl` unaffected; `-NoOpen` pauses locked; auto-paste needs unlocked desktop+free clipboard (brings browser foreground).

## Keep-awake
`TaskPilot-Awake.ps1` hidden from logon task; every `-IntervalSeconds` (50 s) sets `SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED)`; when unlocked+idle ≥ `-IdleSeconds` (30 s) nudges mouse 1 px right/back (~50 ms). Locked: keep-awake remains, no nudge. Single instance `Local\TaskPilotAwake`; cannot unlock `Win+L`/override policy. Test `powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\TaskPilot-Awake.ps1 -DryRun` (`-Once`); test may only reset idle timers (`WakeToRun` off, password lock/lid/battery/IT sleep not overridden).

## Commands
Prefix: `powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\...\TaskPilot\System\scripts\<script>"`
| Script | Flags |
|---|---|
| `TaskPilot-Watch.ps1` | `-Once -DryRun`; `-Once`; `-Once -RunNow`; `-NoAutoPaste`; `-NoOpen`; `-FlowUrl`; `-CopilotUrl`; `-Root`; `-MinRetriggerMinutes` |
| `Install-TaskPilotScheduler.ps1` | (none); `-DryRun`; `-Awake`; `-Status`; `-Remove`; `-Remove -Awake`; `-Startup`; `-EveryMinutes <n>` |
| `TaskPilot-Bridge.ps1` | `-Port 47800`; `-NoBrowser`; `-SchedulerDryRun` |
| `TaskPilot-Awake.ps1` | `-DryRun`; `-Once`; `-IntervalSeconds`; `-IdleSeconds` |

`-Once` one scan exit (scheduler); without loops every `everyMinutes` (manual/Startup), one instance/session (`Local\TaskPilotWatch`). `-DryRun` print findings/prompt, no POST/copy/open/state update (housekeeping runs). `-RunNow` ignores closed schedule/settle/cooldown, pauses locked; scan mutex `Local\TaskPilotWatchScan` skips overlaps. `-Startup` Startup shortcut only/fallback. Bridge `-NoBrowser`, `-SchedulerDryRun` (installer `-DryRun`), `POST /api/run` (output+watchState); default port `47800`, `127.0.0.1` only.

## Without `System/index.html` open / limits
Tasks run page closed/bridge stopped (watcher reads `System/index.html`); `TaskPilot-Windows.vbs` only for board/settings. No Task Scheduler: `shell:startup` shortcut `wscript.exe` `//Nologo "…\System\scripts\Run-Hidden.vbs" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "…\System\scripts\TaskPilot-Watch.ps1"` (loops), similarly `TaskPilot-Awake.ps1`. No admin/licence/cloud connector required. PowerShell 5.1+; PC on, session unlocked, OneDrive synced; watcher only detects/wakes; `everyMinutes` each sleep interval, schedule each scan; changing **Check for work every** re-registers via bridge/installer; `watch.log` triggers/cooldowns/errors. Test `-Once -DryRun`, `Install-TaskPilotScheduler.ps1 -DryRun -Status`. APIs tested Linux pwsh 7.7.1 (rpi4); scheduler validated Win 11 PS 5.1; Windows UI validation required on real PC — record `System/setup-status.md`.
