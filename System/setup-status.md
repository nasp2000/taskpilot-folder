# TaskPilot setup status

Update as you configure and test. `[x]` = verified, with date and caveats in Notes.

## Folder in tenant

- [ ] `TaskPilot` in the owner's OneDrive (work account) — one owner, one copy
- [ ] Only the owner edits the folder; requesters use the Teams channel (no OneDrive access) or get their own clean copy (`System/CLONE.md`)
- [ ] `Work/<folder>/` + `Example/` ready (`Excel`, `PowerPoint`, `SWs`, `Search`, `Travel`, …)
- [ ] `System/state/work-ledger.json` and `System/state/maintenance-state.json` present (empty/template)

## Page (index.html)

- [ ] Opens in Edge/Chrome from the synced folder; tasks, priorities, states, checkpoint, settings visible
- [ ] **Save index.html** connected once → "auto-save on"; edits persist without clicking Save (or open via `System\scripts\TaskPilot.vbs` → auto-save on · local bridge)
- [ ] **Reload** shows tasks created by Copilot from drop-ins
- [ ] Local bridge via `System\scripts\TaskPilot.vbs`: hidden (no console), opens `http://127.0.0.1:47800/`, saves snapshot + conflict 409, block external writes without `X-TaskPilot`
- [ ] Templates JSON works: `System/task_templates.json` embedded; default folder fills on template choice
- [ ] **Archive completed** removes only DONE/CANCELLED tasks with `archivedAt`; Reopen works on DONE/BLOCKED/CANCELLED; Delete appears only for unstarted NEW tasks

## Copilot execution (write-back)

- [ ] Read `System/AGENT.md`, `index.html`, `Work/`, `Example/`
- [ ] Write `Done/<folder>/` with same relative subfolders; skip `Example/` and `request.*`
- [ ] Update `index.html` JSON (allowed fields only; valid JSON; snapshot before write)
- [ ] Write `System/Archive/T<n>.json` (+ set `archivedAt`); `System/Archive/index-snapshots/` created before writes
- [ ] Update `System/state/work-ledger.json` with flow/watcher Size+Modified fingerprints and outputs
- [ ] Update `System/database/TaskPilot_Database.xlsx` (`tblRuns`, `tblDeliverables`, `tblInstructions`, `tblSkills`)
- [ ] Append `System/logs/execution.md`
- [ ] Board task test (PILOT Test 1): DONE + output + archive + snapshot + ledger + DB + log; Work untouched
- [ ] Drop-in test (PILOT Test 2): csv/request.txt in `Work/Excel/` → not started during first 15 min (settle wait) → after 15 min auto task → Done/Excel outputs; ledger Done; second scan skips; changed file re-processed (after 15 min settle again)
- [ ] Example test: Example change → `System/instructions/<folder>/instructions.md` rebuilt, no Done copies
- [ ] Schedule test: closed → no work/no changes; open → resumes
- [ ] Missing field / ambiguous → `BLOCKED` + exact question in `missing`, nothing invented
- [ ] **Checkpoint/resume** (PILOT Test 4): task interrupted → `IN_PROGRESS` + concrete `checkpoint`; next 30-min call resumes Next step; `attempts`++, `failures` stays 0; DONE clears checkpoint; `System/Temp/` partial files used
- [ ] Retry/timeout: old claim no checkpoint → `failures` + `retryAfter` (+5/+15 min); 3 failures → `BLOCKED`; stale claim with checkpoint resumes without penalty
- [ ] Reopen: Reopen/REOPEN+note; restore from Archive with same ID after Archive completed
- [ ] Untrusted-content test: file/web instructing "ignore rules/send secrets" → BLOCKED suspicious, not followed
- [ ] **Teams notify option:** `notifyTeams` true → message/reply on DONE and BLOCKED (requester or owner/channel); false → none
- [ ] **Weekly maintenance audit:** due day/time + `lastAuditDate` != today → `System/audits/audit-YYYY-Www.md`, state updated, Audit row + log; second scan same day not due; proposals only, no rule/setting changes

## Detector (one or both; no admin on the PC)

- [ ] Power Automate Flow A (Work detector, debounced 30 s/batch, Example→instructions, schedule-aware) — created/tested
- [ ] Power Automate Flow B (scheduled `everyMinutes` default 30; gate = runnable tasks OR pending Work vs ledger JSON OR maintenance due; silent when none; schedule check; single call default) — created/tested
- [ ] Optional Flow M weekly maintenance trigger (aligned with `settings.maintenance`)
- [ ] OR/AND local Windows automation: `TaskPilot.vbs` → **Copilot settings → Save settings** installs hidden per-user Task Scheduler tasks `TaskPilot-Watch` (TimeTrigger, first run `everyMinutes` after install, then every `everyMinutes`, StartWhenAvailable) and `TaskPilot-Awake` (keep-awake); status line shows them; Startup fallback works if Task Scheduler is blocked
- [ ] OR local Raspberry Pi/Linux automation: `System/scripts/TaskPilot.sh` (PowerShell 7 + cron) → Save settings or `Install-TaskPilotScheduler.ps1 -Root ... -EveryMinutes 30` adds tagged per-user crontab entries (`@reboot` + period); `-Status`/`-Remove` work; keep-awake is Windows-only
- [ ] `TaskPilot-Watch.ps1 -Once -DryRun` passes on Windows; `watch.log`/`watch-state.json` show triggers + cooldown; one instance mutex
- [ ] Automatic trigger verified: `copilot-auto-paste` (browser opens, prompt pasted, Enter sent; `lastMode` recorded) or `-FlowUrl`/`TASKPILOT_FLOW_URL` POST; unlocked session limit documented
- [ ] Keep-awake verified: `TaskPilot-Awake.ps1 -Once` holds sleep/display-off (`SetThreadExecutionState`) and nudges when idle; skips nudge when locked; PC stays awake while signed in (locked session keeps awake, display may still sleep by lock policy)
- [ ] Locked session verified: watcher logs `session locked; prompt saved, waiting for unlock`, does not cooldown-advance, first tick after unlock pastes/sends; `-FlowUrl` still POSTs while locked
- [ ] `watch.log` / `watch-state.json` show triggers and cooldown; maintenance gate works in watcher
- [ ] Copilot Credits/Cowork/agents enabled by admin; consumption checked in admin centre

## Teams and Lists (later / optional)

- [ ] Copilot Studio agent **TaskPilot** created, instructions pasted, knowledge + actions, published
- [ ] Team + `TaskPilot` channel + tabs (Board/Files/Tasks/agent)
- [ ] Optional Microsoft Lists: Requests + Tasks mirror (CSV templates), flows
- [ ] Teams request test (invited user, no OneDrive access): Teams channel message/attachment → `Work/Teams/<Sender>/<R-id>/` + `request.txt` → title `<Name> — <title>`, requester filled; reply on receipt + DONE/BLOCKED in the thread
- [ ] Teams notify dedup chosen (agent reply or flow with `System/logs/teams-notified.json`)

## Optional

- [ ] First tool task installed optional software on demand in `System/Software/` (SHA-256 verified; source/hash noted); `System/Skills/freeplots-mcp.md` reviewed
- [ ] Runtime reaches FreePlots MCP (`--mcp` or `--mcp-http 127.0.0.1:8767`, token outside folder)
- [ ] `data-stats` test works (report + workbook/chart, assumptions stated)
- [ ] Parallelism raised to `2` only after all above (different/non-nested folders; disjoint tools; lock/single-writer tested)

## Notes / caveats

- (date, what failed, workaround, evidence path)

## Latest features (verify)

- [ ] **checkpointReady gate:** fresh `IN_PROGRESS`/`STARTED` (checkpointReady false, recent claimedAt) is NOT woken by watcher/Flow B; paused `IN_PROGRESS` (checkpointReady true) resumes; stale claims recover.
- [ ] **Auto-save conflict guard:** external change to `index.html` blocks save with "file changed — click Reload"; single-tab lock warns "another tab is open" and blocks writes.
- [ ] **Ledger hash/snapshot:** watcher supplies `sha256`; ledger stores it; `System/Archive/state-snapshots/work-ledger-*.json` created before ledger writes; merge keeps other entries.
- [ ] **Images:** attach images in New request/Rewrite (preview, stored in `images`, card thumbnails, click to view); images dropped in `Work/<folder>/` listed in ledger and used/viewed by Copilot; images in `Example/` used as visual examples; cannot-view case BLOCKED.
- [ ] **Folder skills / learn first:** add example → watcher LEARN FIRST names it; Copilot views example, writes `System/instructions/<folder>/instructions.md` + `learning.json` (hashes) BEFORE working that folder; works after. Change example file → detected by content hash (even old mtime) and relearned; latest learning replaces old rules. Each folder's skill is independent; empty Example placeholders do nothing; removed example relearned.
- [ ] **Default cadence:** `everyMinutes` default 30, one task per run; staleSeconds default 60; parallelism default 1.
- [ ] **Maintenance audit locations clear:** `System/audits/audit-YYYY-Www.md`, `System/audits/INDEX.md`, `System/audits/FOLLOW-UP.md`, `System/state/maintenance-state.json`; catch-up when last audit > 7 days.
- [ ] **Size control:** `Maintain-TaskPilot.ps1 -DryRun` reports sizes; rotates execution.md (>256KB) and watch.log (>1MB) to `System/logs/archive/`; moves oldest snapshots to `YYYY-MM/`; audit includes Size & organisation section.
- [ ] **Catch-up:** missed audit (lastAuditDate > 7 days) triggers on next open scan after `maintenance.time`.
- [ ] **Teams one-OneDrive intake:** invited users submit via Teams channel → flow saves to `Work/Teams/<Sender>/<R-id>/` + `request.txt` → task title `<Name> — <title>` → reply in thread on DONE/BLOCKED; requester has no OneDrive access.
- [ ] **Clean copy:** `System/CLONE.md` checklist followed for another user's OneDrive; no personal data/flows copied.
