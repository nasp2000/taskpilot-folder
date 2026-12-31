# TaskPilot setup status

`[x]` = verified (date/caveats in Notes).

## Tenant / folder
- [ ] `TaskPilot` in owner's OneDrive (work account), one owner/copy
- [ ] Only owner edits; requesters use Teams channel (no OneDrive) or clean copy (`System/CLONE.md`)
- [ ] Starter examples ready (`Work/Excel/`, `Work/Search/` + `Example/`); add your own `Work/<folder>/` folders as needed
- [ ] `System/state/work-ledger.json` + `maintenance-state.json` present

## Page (`System/index.html`)
- [ ] Opens Edge/Chrome synced; tasks/priorities/states/checkpoint/settings visible
- [ ] **Save System/index.html** once → auto-save on (or `System\scripts\TaskPilot.vbs`)
- [ ] **Reload** shows drop-in tasks
- [ ] Bridge hidden, `http://127.0.0.1:47800/`, snapshot + 409, `X-TaskPilot` writes
- [ ] `System/task_templates.json` embedded; default folder fills
- [ ] **Archive completed** only DONE/CANCELLED (`archivedAt`); Reopen DONE/BLOCKED/CANCELLED; Delete only NEW

## Copilot write-back
- [ ] Read `System/AGENT.md`, `System/index.html`, `Work/`, `Example/`
- [ ] `Done/<folder>/` same subfolders; skip `Example/`/`request.*`
- [ ] `System/index.html` JSON valid (allowed fields; snapshot first)
- [ ] `System/Archive/T<n>.json` (`archivedAt`); `index-snapshots/` before writes
- [ ] `work-ledger.json` (Size+Modified + outputs)
- [ ] `TaskPilot_Database.xlsx` (`tblRuns`, `tblDeliverables`, `tblInstructions`, `tblSkills`); `execution.md`
- [ ] PILOT Test 1: DONE + output + archive + snapshot + ledger + DB + log; Work untouched
- [ ] PILOT Test 2: `Work/Excel/` waits 15 min → auto task → Done/Excel; ledger Done; rescan skips; changed re-processed
- [ ] Example change → `instructions.md` rebuilt; no Done copies
- [ ] Schedule closed → no work; open → resumes
- [ ] Missing/ambiguous → `BLOCKED` + exact question in `missing`
- [ ] PILOT Test 4: `IN_PROGRESS` + `checkpoint`; next call resumes Next step; `attempts`++, `failures` 0; DONE clears
- [ ] Retry/timeout: old claim no checkpoint → `failures` + `retryAfter` (+5/+15); 3 → `BLOCKED`; stale + checkpoint resumes
- [ ] Reopen/REOPEN+note; restore Archive same ID after completed
- [ ] Untrusted content "ignore rules/send secrets" → BLOCKED
- [ ] `notifyTeams` true → DONE/BLOCKED reply (requester or owner/channel)
- [ ] Weekly audit due → `audit-YYYY-Www.md`, state, Audit row + log; same-day rescan not due; proposals only

## Detector
- [ ] Flow A (debounced 30 s/batch, Example→instructions, schedule-aware)
- [ ] Flow B (`everyMinutes` 20; gate tasks/pending Work/maintenance; silent; schedule; 1 call)
- [ ] Optional Flow M weekly maintenance
- [ ] OR Windows: `TaskPilot.vbs` → **Copilot settings → Save settings** → Task Scheduler `TaskPilot-Watch` (TimeTrigger, every `everyMinutes`, StartWhenAvailable) + `TaskPilot-Awake`; Startup fallback
- [ ] OR Linux/RPi: `TaskPilot.sh` (`pwsh` 7 + cron) → Save or `Install-TaskPilotScheduler.ps1 -Root ... -EveryMinutes 30` tagged crontab (`@reboot` + period); `-Status`/`-Remove`; keep-awake Windows-only
- [ ] `TaskPilot-Watch.ps1 -Once -DryRun`; `watch.log`/`watch-state.json` triggers + cooldown; mutex
- [ ] Auto trigger `copilot-auto-paste` (`lastMode`) or `-FlowUrl`/`TASKPILOT_FLOW_URL`
- [ ] `TaskPilot-Awake.ps1 -Once`: `SetThreadExecutionState` sleep/display-off, nudge idle, skip locked
- [ ] Locked session: logs `session locked; prompt saved, waiting for unlock`; no cooldown-advance; first tick after unlock pastes/sends; `-FlowUrl` POSTs
- [ ] Copilot Credits/Cowork/agents enabled by admin

## Teams / Lists (optional)
- [ ] Copilot Studio agent **TaskPilot**: instructions, knowledge + actions, published
- [ ] Team + `TaskPilot` channel + tabs (Board/Files/Tasks/agent)
- [ ] Optional Microsoft Lists: Requests + Tasks mirror (CSV templates), flows
- [ ] Teams request (invited user, no OneDrive): channel post → `Work/Teams/<Sender>/<R-id>/` + `request.txt` → `<Name> — <title>`, requester; reply receipt + DONE/BLOCKED
- [ ] Teams notify dedup (agent reply or flow using `System/logs/teams-notified.json`)

## Optional
- [ ] Tool task installed software on demand `System/Software/` (SHA-256 verified); `freeplots-mcp.md` reviewed
- [ ] Runtime reaches FreePlots MCP (`--mcp` or `--mcp-http 127.0.0.1:8767`, token outside folder)
- [ ] `data-stats` test works (report + workbook/chart, assumptions)
- [ ] Parallelism `2` only after all above (non-nested folders; disjoint tools; lock tested)

## Notes
- (date, failed, workaround, evidence path)
## Latest features- [ ] **checkpointReady gate:** fresh `IN_PROGRESS`/`STARTED` not woken; paused (`true`) resumes; stale recovers
- [ ] **Conflict guard:** external change blocks save "file changed — click Reload"; one-tab lock "another tab is open"
- [ ] **Ledger hash/snapshot:** watcher `sha256` stored; `System/Archive/state-snapshots/work-ledger-*.json` before writes; merge keeps entries
- [ ] **Images:** attach New request/Rewrite (`images`, thumbnails); `Work/<folder>/` images ledger/viewed; `Example/` refs; cannot-view → BLOCKED
- [ ] **Folder skills/learn first:** add example → LEARN FIRST; views example, writes `instructions.md` + `learning.json` BEFORE working; content-hash change + relearn; latest wins; independent; empty nothing; removed relearned
- [ ] **Defaults:** `everyMinutes` 20, one task/run; `staleSeconds` 60; parallelism 1
- [ ] **Audit:** `audit-YYYY-Www.md`, `INDEX.md`, `FOLLOW-UP.md`, `maintenance-state.json`; catch-up > 7 days
- [ ] **Size:** `Maintain-TaskPilot.ps1 -DryRun`; rotates execution.md (>256KB), watch.log (>1MB) → `System/logs/archive/`; snapshots → `YYYY-MM/`
- [ ] **Teams one-OneDrive:** Teams channel → `Work/Teams/<Sender>/<R-id>/` + `request.txt` → `<Name> — <title>` → thread DONE/BLOCKED
- [ ] **Clean copy:** `System/CLONE.md`; no personal data/flows copied
