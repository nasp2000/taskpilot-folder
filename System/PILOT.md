# Minimum pilot (do this first)

Goal: prove the whole loop on one small board task and one drop-in request before widening the system. **Parallelism 1**, scheduled detector (Power Automate Flow B **or** the local Windows watcher), browser can stay closed. Fixtures are in `System/pilot/` (they are not in `Work/`, so they are never processed by accident).

## Preconditions

- `TaskPilot` is in the company OneDrive/SharePoint and synced to a Windows PC (or open in the tenant).
- `index.html` settings: `parallelism: 1`, `schedule` open for the test (e.g. all day or a window covering now), `everyMinutes: 30` (or lower for the pilot), `staleMinutes: 60`.
- For Test 3 (folder skills): empty `Work/<folder>/Example/` placeholders are fine to start; add/change examples as the test says. `System/instructions/<folder>/learning.json` is written by Copilot.
- Copilot has access to the folder with **write** actions for `Done/`, `System/Archive/`, `System/state/`, `System/database/TaskPilot_Database.xlsx`, `System/logs/execution.md`, `System/instructions/`, `System/Skills/`, and `index.html`.
- Detector ready: either Flow B (see `POWER_AUTOMATE.md`) **or** `System/scripts/TaskPilot-Watch.ps1` (see `WINDOWS_WATCHER.md`; run with `-Once -DryRun` first). Close any browser tab with `index.html` to prove headless work.

## Test 1 — board task (T1)

1. Copy `System/pilot/board/machines.csv` to `Work/Excel/machines.csv`.
2. Open `index.html` → **New request**:
   - Template: `Blank (custom request)`; Folder: `Excel`; Type: `DOC`; Priority: `Normal`; Tools: `Word, Excel`.
   - Title: `Pilot T1 — machines summary`.
   - Request: `Using Work/Excel/machines.csv, create a one-page summary report at Done/Excel/T1_machines_summary.docx using System/templates/Technical_Report.docx: total machines, count by Department and by Status, and list machines Under maintenance or Retired. Note any assumptions. Follow System/AGENT.md.`
   - Criteria: `Report exists at Done/Excel/T1_machines_summary.docx; counts match the CSV (6 machines; counts by department/status correct); no invented data; stored in the right folder.`
3. Save task, **Save index.html**, close the tab.
4. Trigger the agent: wait for the scheduled scan / watcher, or paste the **Copy prompt** text via `System/prompt_start.md`. (If you use a schedule window, ensure it is open.)
5. Expect:
   - `Done/Excel/T1_machines_summary.docx` exists and opens.
   - `index.html`: T1 `state: DONE`, `output: Excel/T1_machines_summary.docx`, `checkpoint` empty; `attempts >= 1`.
   - `System/Archive/T1.json` exists (`archivedAt` + task with `archivedAt` set).
   - `System/Archive/index-snapshots/` has at least one `index-*.html` snapshot.
   - `System/database/TaskPilot_Database.xlsx`: `Runs` row(s) for T1 and `Deliverables` row for the file.
   - `System/logs/execution.md` has a T1 line.
   - `Work/Excel/machines.csv` unchanged.

## Test 2 — drop-in request (T2)

1. Copy `System/pilot/dropin/measurements.csv` and `System/pilot/dropin/request.txt` into `Work/Excel/` (directly in that folder, not in `Example/`).
2. Trigger the detector (this is the "real drop-in" — no task created by hand). For Flow B, the scan must see the new files vs `System/state/work-ledger.json`; for the Windows watcher run `TaskPilot-Watch.ps1 -Once -DryRun` immediately: expect it to report `waiting for 2 Work file(s) to settle (15 min in Work) - no pending work`. Files in `Work/` only start after being there **15 minutes**; after 15 minutes run `-Once` (or wait for the loop) and the files are listed as pending.
3. Expect:
   - Copilot creates the next task (T2) with folder `Excel`, title from the request/file name, request from `request.txt`, tools including Excel/Word (template blank or data-stats), state eventually `DONE`.
   - `Done/Excel/T2_measurements_summary.docx` (or `T<n>_...`) exists with correct count (10), mean (12.91), min (12.4), max (13.2) and formulas/assumptions.
   - `System/state/work-ledger.json` has entries for `Excel/measurements.csv` (state `DONE`, size, modified, outputs) and `Excel/machines.csv` (if the agent logged it; either `DONE` or not present if only board tasks tracked) — at minimum `Excel/measurements.csv` is `DONE` with outputs; `Excel/request.txt` is NOT in `Done/` or the ledger as a work file.
   - `System/Archive/T2.json` exists; DB + log updated.
4. Trigger the detector again (second scan / `-Once -DryRun`): it must show **no pending work** / be silent (unchanged `measurements.csv` skipped via ledger). `Done/` does not gain duplicates.

## Test 3 — folder skills: learn first, change detection, one skill per folder

1. Add examples to `Work/Search/Example/` (e.g. a small input file + the expected output file or notes). Trigger the detector (`TaskPilot-Watch.ps1 -Once -DryRun` or Flow A/B). Expect:
   - the prompt lists `LEARN FIRST` for `Work/Search/Example/` with the file(s) and reason (`+ ... (new)`, or `folder skill missing`);
   - any task or Work file in `Search` is flagged `LEARN FIRST (folder skill pending)`.
2. Ask Copilot to work a `Search` task or `Search` file immediately. Expect it to FIRST view every file in `Work/Search/Example/`, write `System/instructions/Search/instructions.md` and `System/instructions/Search/learning.json` (every example: `sha256`, `size`, `modified`; plus `learnedAt`, `folder`, `skill`), log an `Instructions` row — and ONLY THEN work the `Search` file.
3. Re-scan (`-Once -DryRun`): `Search` must no longer be listed under LEARN FIRST (hashes match `learning.json`), and runnable `Search` work is no longer flagged pending learning.
4. Change an example (edit its content, even restore an old timestamp with `touch`/PowerShell): re-scan must still detect it by content hash (`~ ... (changed)`) and flag `Search` again; a `Search` task/file must wait for relearn. Copilot views the changed example, rewrites `instructions.md` so the latest learning replaces old rules (no stale contradictions), updates `learning.json`, then works.
5. Independence: add an example to `Work/Excel/Example/`. Only `Excel` is pending; `Search` stays learned and its skill untouched. Remove an example from `Search/Example/`: re-scan lists `- ... (removed)`, Copilot relearns from the remaining examples (or `examples: {}` if empty).
6. Edge: empty `Example/` placeholders with no prior learning show nothing; a `learning.json` with a wrong hash re-triggers LEARN FIRST; an unreadable example -> `BLOCKED` with exact question, no output from stale rules.

## Test 4 — checkpoint / resume drill (30-minute loop)

1. Create a short board task T3 (folder `Excel`, tools `Excel`) that takes more than one step, e.g. `Using Work/Excel/machines.csv, build a 2-sheet workbook: Sheet 'ByDept' and Sheet 'ByStatus' with counts and a short README in Done/Excel/T3_workbook/README.md.`
2. Tell Copilot (or let the first run hit its limit): `Work T3 in chunks: do the first step, write the checkpoint (Done / In progress / Next step / Open questions) and leave it IN_PROGRESS; do not finish now.`
3. Expect after run 1: T3 `state: IN_PROGRESS`, `checkpoint` non-empty with a concrete `Next step`, `claimedAt` = run time, archive refreshed, snapshot present. `Done/` may contain partial files (listed in the checkpoint).
4. Trigger the next call (or wait 30 min): the gate only wakes Copilot for `IN_PROGRESS` when `checkpointReady: true` (or the claim is stale > `staleMinutes`) — a fresh `IN_PROGRESS` with `checkpointReady: false` is skipped (no overlapping runs). Copilot must read `checkpoint`, verify partial files and **continue from Next step** — not restart, not mark `BLOCKED`/failure. Expect T3 `DONE`, `checkpoint` cleared, `checkpointReady: false`, `attempts` incremented, `failures` still 0.
6. Optional failure drill: set a task `STARTED` with old `claimedAt` (older than `staleMinutes`), no checkpoint, `failures: 0`; next run should set `NEW` with `retryAfter` +5 min and `failures: 1` (not run immediately). With a checkpoint it should resume instead.

## Test 5 — write-back validation

- `index.html` JSON block parses (open the page or run `System/scripts/…`/Copilot check); templates block unchanged; `settings` unchanged.
- `Done/` mirrors `Work/` relative subfolders; `Example/` and `request.*` never copied.
- Folder skills: every folder with examples has current `System/instructions/<folder>/instructions.md` + `learning.json` matching the Example hashes; changed examples were relearned before work (latest wins); folder skills are independent; `Example/` untouched.
- `System/setup-status.md`: tick the verified boxes with date and evidence.

## Stop / fix before widening

If Test 1 or 2 fails on writes (agent cannot edit `index.html`/Excel/Done), stop and fix the action/connector (or use the Flow action to write on the agent's behalf). Do not enable `parallelism: 2`, Teams multi-user, Microsoft Lists or FreePlots MCP until Tests 1–3 pass. Record every failure in `System/setup-status.md` with the exact error and the workaround.
