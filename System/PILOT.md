# Minimum pilot (do this first)

Prove the loop on one small board task and one drop-in before widening. **Parallelism 1**, scheduled detector (Flow B **or** local Windows watcher), browser may stay closed. Fixtures `System/pilot/` (not in `Work/`).

## Preconditions

- Company OneDrive/SharePoint synced to Windows PC (or open in tenant); Copilot **write** actions for `Done/`, `System/Archive/`, `System/state/`, `System/database/TaskPilot_Database.xlsx`, `System/logs/execution.md`, `System/instructions/`, `System/Skills/`, `System/index.html`.
- Detector ready: Flow B (`POWER_AUTOMATE.md`) **or** `System/scripts/TaskPilot-Watch.ps1` (`WINDOWS_WATCHER.md`; `-Once -DryRun` first); close any `System/index.html` tab.

## Test 1 — board task (T1)

1. Copy `System/pilot/board/machines.csv` → `Work/Excel/machines.csv`.
2. **New request**: `Blank (custom request)`; Folder `Excel`; Type `DOC`; Priority `Normal`; Tools `Word, Excel`; Title `Pilot T1 — machines summary`; Request `Using Work/Excel/machines.csv, create a one-page summary report at Done/Excel/T1_machines_summary.docx using System/templates/Technical_Report.docx: total machines, counts by Department/Status, list Under maintenance/Retired; note assumptions. Follow System/AGENT.md.`; Criteria `File exists; counts match CSV (6 machines); no invented data; right folder.`
3. Save task, **Save System/index.html**, close tab; trigger scan/watcher or **Copy prompt** (`System/prompt_start.md`; schedule open).
4. Expect: file exists/opens; T1 `DONE`, `output`, checkpoint empty, `attempts >= 1`; `System/Archive/T1.json` (`archivedAt`); `index-snapshots/`; DB `Runs`+`Deliverables`; `execution.md`; `Work/Excel/machines.csv` unchanged; tick `setup-status.md`.

## Test 2 — drop-in (T2)

1. Copy `System/pilot/dropin/measurements.csv` + `request.txt` → `Work/Excel/` (not `Example/`).
2. Trigger: Flow B vs `work-ledger.json`; watcher `TaskPilot-Watch.ps1 -Once -DryRun` → `waiting for 2 Work file(s) to settle (15 min in Work) - no pending work`; start after **15 min**; then `-Once` lists pending.
3. Expect T2 (`Excel`, request from `request.txt`, tools incl. Excel/Word) → `DONE`; `T2_measurements_summary.docx` count 10, mean 12.91, min 12.4, max 13.2, formulas/assumptions; ledger `Excel/measurements.csv` (`DONE`, size, modified, outputs) + `machines.csv` if logged; `request.txt` not in `Done/`/ledger; `Archive/T2.json`; DB+log.
4. Trigger again → silent/no pending; no duplicates.

## Test 3 — folder skills

1. Add `Work/Search/Example/` examples; trigger → `LEARN FIRST` (`+ ... (new)` or `folder skill missing`); `Search` work flagged pending.
2. Work a `Search` task: FIRST view every example, write `System/instructions/Search/instructions.md` + `learning.json` (per example `sha256`/`size`/`modified`, `learnedAt`/`folder`/`skill`), log `Instructions` row — THEN work.
3. Re-scan: `Search` not LEARN FIRST. Change example (old mtime ok) → hash detect `~ ... (changed)`, work waits; Copilot rewrites `instructions.md` (latest replaces old), updates `learning.json`, then works.
4. Add `Work/Excel/Example/` → only `Excel` pending; `Search` untouched. Remove `Search/Example/` → `- ... (removed)`; relearn remaining (`examples: {}` if empty).
5. Empty placeholders nothing; wrong hash re-triggers; unreadable example → `BLOCKED` exact question.

## Test 4 — checkpoint / resume

1. Short board task T3 (`Excel`, tools `Excel`): `Using Work/Excel/machines.csv, build a 2-sheet workbook: Sheet 'ByDept' and Sheet 'ByStatus' with counts and Done/Excel/T3_workbook/README.md.`
2. Tell Copilot: `Work T3 in chunks: first step, write checkpoint (Done / In progress / Next step / Open questions), leave IN_PROGRESS; do not finish.`
3. Run 1: `IN_PROGRESS`, concrete `checkpoint`, `claimedAt`=run time, archive/snapshot; partials in `Done/` listed.
4. Next call: gate wakes `IN_PROGRESS` only if `checkpointReady: true` or stale > `staleMinutes`; fresh `false` skipped. Copilot continues Next step → `DONE`, checkpoint cleared, `checkpointReady: false`, `attempts`++, `failures` 0.
5. Failure drill: `STARTED` old `claimedAt`, no checkpoint, `failures: 0` → `NEW`, `retryAfter` +5 min, `failures: 1`; with checkpoint resumes.

## Test 5 — validation / stop

`System/index.html` JSON parses; templates/settings unchanged; `Done/` mirrors `Work/`; `Example/`/`request.*` never copied; each example folder has current `instructions.md` + `learning.json`; skills independent. Tick `setup-status.md` with date/evidence.
If Test 1/2 fails on writes, fix action/connector (or Flow writes for agent). Do not enable `parallelism: 2`, Teams multi-user, Microsoft Lists or FreePlots MCP until Tests 1–3 pass. Record failures in `System/setup-status.md` with error/workaround.
