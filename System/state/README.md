# System state — Work ledger (JSON)

`update-state.json` (gitignored): self-update state (`System/automations/SELF_UPDATE.md`). `work-ledger.json` = authoritative tracking of every input in `Work/` (outside `Example/`/`request.*`); the watcher creates/links drop-in entries and the runner writes final state/outputs deterministically (Copilot/agents may update it on manual flows), flow supplies metadata (`Name`, `Size`, `Modified`). `System/database/TaskPilot_Database.xlsx` = view only.

```json
{ "schema": "taskpilot.work-ledger.v1", "updated": "2026-12-27 23:50",
  "files": { "Excel/prices.xlsx": {
    "task": "T1", "state": "DONE", "size": 12345, "modified": "2026-12-27T23:00:00Z",
    "sha256": "9f2c...e1", "outputs": ["Excel/T1_prices_fixed.xlsx"], "updatedAt": "2026-12-27 23:45" } } }
```
- `files` keys rel. `Work/` (slashes); `outputs` rel. `Done/` (same subfolders); `task` = `T<n>`.
- Processed inputs get `<original>.taskpilot-done` in `Work/` (schema `taskpilot.work-done.v1`); originals are never renamed/moved/deleted by TaskPilot — only the user deletes them.
- `size` (bytes) + `modified` (ISO/UTC OneDrive/SharePoint metadata from flow/file action) = fingerprint; else use flow values, don't invent — read metadata or leave pending.

## Rules
- **Skip** if `DONE`, `size`+`modified` match, all `outputs` in `Done/`. **Process** if no entry, fingerprint differs, state != `DONE`, or output missing.
- State flow: `IN_PROGRESS`+`task` (create/claim in `System/index.html`) → `DONE`/`outputs`/`updatedAt` or `BLOCKED`+`task`. Changed file replaces entry; old outputs stay in `Done/` (or superseded); history in `Runs`/`Archive`.
- No secrets/personal data (paths, metadata, task IDs, outputs). `Example/**`/`request.*` never get entries; example learning per folder in `System/instructions/<folder>/learning.json`.
- Flow may pass pending files (`Name`, `Size`, `LastModified`): use exact values; else read metadata with file tools; unavailable → never mark `DONE` on guess; ask/leave pending.
- **Fingerprint:** `sha256` (local Windows watcher) preferred; if present compare it; else `size`+`modified` (Power Automate supplies).
- **Snapshot before write:** copy to `System/Archive/state-snapshots/work-ledger-YYYYMMDD-HHMMSS.json` (old → `YYYY-MM/`; never delete).
- **Merge, don't overwrite:** re-read, apply only changed entries (`relpath` keys), keep others, write, retry once on OneDrive conflict.
- `System/database/TaskPilot_Database.xlsx` append-only (`Runs`, `Deliverables`, `Instructions`, `Skills`), not source of truth; optional `Work` report sheet from JSON.
