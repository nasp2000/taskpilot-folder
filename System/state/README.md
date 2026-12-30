# System state — Work ledger (JSON)

`update-state.json` (runtime, gitignored) stores the last self-update commit/check/backup (`System/automations/SELF_UPDATE.md`).

`work-ledger.json` is the authoritative tracking of every input file in `Work/` (outside `Example/` and `request.*`). Copilot updates it; the flow supplies the file metadata (`Name`, `Size`, `Modified`) so fingerprints do not depend on the agent guessing file stats. The Excel workbook `System/database/TaskPilot_Database.xlsx` is a view/record of actions only.

## Schema

```json
{
  "schema": "taskpilot.work-ledger.v1",
  "updated": "2026-12-27 23:50",
  "files": {
    "Excel/prices.xlsx": {
      "task": "T1",
      "state": "DONE",
      "size": 12345,
      "modified": "2026-12-27T23:00:00Z",
      "sha256": "9f2c...e1",
      "outputs": ["Excel/T1_prices_fixed.xlsx"],
      "updatedAt": "2026-12-27 23:45"
    }
  }
}
```

- `files` keys are paths relative to `Work/` (forward slashes).
- `state`: `PENDING`, `IN_PROGRESS`, `DONE`, `BLOCKED`, `SUPERSEDED`.
- `size` (bytes) and `modified` (ISO/UTC string from OneDrive/SharePoint metadata, supplied by the flow or the file action) are the fingerprint. For files listed by hand without metadata, use the values the flow passes; never invent them — read metadata or leave the file pending for the next flow trigger.
- `outputs`: finished files relative to `Done/` (the same relative subfolders as the input).
- `task`: `T<n>` handling the file.

## Rules

- **Skip** a file when state is `DONE`, `size` + `modified` match, and every file in `outputs` exists in `Done/`.
- **Process** a file when it has no ledger entry, or the fingerprint differs, or state is not `DONE`, or an output is missing (treat as pending again).
- Before working a pending file, set state `IN_PROGRESS` + `task` (create/claim a task in `index.html`). On finish set `DONE`, `outputs`, `updatedAt`; on a blocking problem set `BLOCKED` with `task`.
- A changed version of a file replaces the ledger entry; the previous outputs stay in `Done/` (or are superseded by the new ones) and the `Work` history is in `Runs`/`Archive`.
- Never store secrets or personal data in the ledger — only paths, metadata, task IDs and outputs.
- `Example/**` and `request.*` never get ledger entries. Example learning is tracked per folder in `System/instructions/<folder>/learning.json` (content hashes of the examples the folder skill was learned from), not in this ledger.
- The flow may pass the list of pending files (with `Name`, `Size`, `LastModified`) in the prompt; use those exact values for the fingerprint. Without the flow, read file metadata with your file tools. If metadata is unavailable, do not mark `DONE` on a guess — ask or leave it pending for the flow.

## Excel view

`System/database/TaskPilot_Database.xlsx` keeps append-only records (`Runs`, `Deliverables`, `Instructions`, `Skills`). It is not the source of truth for Work file state — that is this JSON ledger. Optionally add a `Work` report sheet from this JSON if you want a spreadsheet view.


## Hash, snapshots and merge

- **Fingerprint:** `sha256` (content hash from the local Windows watcher) is preferred; if an entry has `sha256`, compare it with the supplied hash. If no hash exists, fall back to `size` + `modified` (Power Automate supplies these). Never invent metadata.
- **Snapshot before write:** before saving the ledger, copy it to `System/Archive/state-snapshots/work-ledger-YYYYMMDD-HHMMSS.json` (old snapshots are moved into `YYYY-MM/` folders by housekeeping; never delete).
- **Merge, don't overwrite:** right before writing, re-read the current ledger, apply only the entries you changed (`relpath` keys), keep all other entries, write, and retry once on a OneDrive conflict. This prevents losing entries added by another run or a Teams intake flow.
