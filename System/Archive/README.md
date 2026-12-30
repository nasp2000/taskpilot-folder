# Archive — every task kept for later

Copilot keeps one snapshot per task here so any task can be found and reopened later, even after it is finished or removed from `index.html`.

## Files

`Archive/T<n>.json` (e.g. `Archive/T1.json`, `Archive/T12.json`) — one file per task ID:

```json
{
  "archivedAt": "2026-12-27 23:40",
  "task": {
    "id": "T1",
    "title": "Source 316L sheet",
    "template": "materials",
    "state": "DONE",
    "type": "DOC",
    "folder": "SWs",
    "tools": "Web search, Excel",
    "requester": "Ana Silva (ana.silva@company.com)",
    "fields": { "material": "316L stainless steel sheet 2 mm" },
    "sites": ["Europages — https://www.europages.co.uk/"],
    "notes": "",
    "priority": "Normal",
    "notBefore": "",
    "request": "...",
    "criteria": "...",
    "reopenNote": "",
    "output": "SWs/T1_material_sourcing.docx",
    "lastProgress": "...",
    "missing": "",
    "createdAt": "2026-12-27",
    "updatedAt": "2026-12-27 23:40"
  }
}
```

## Rules (Copilot)

- Write or refresh `Archive/T<n>.json` whenever you work a task and whenever its state changes; it must exist for every task you touch, and always when a task becomes `DONE` or `CANCELLED`.
- `task` is a complete snapshot of the task object from `index.html` at that moment (all fields). Never drop the template, fields, sites, request, criteria, output or reopen note — those are what make reopening possible.
- The archive is append/history: never delete files here, never reuse an ID for a different task. If a task is worked again, overwrite its snapshot with the newer state and keep the same ID.
- **Reopening:** if the task is still in `index.html`, the user (or Teams request) sets it to `REOPEN` with a new `reopenNote` — or clicks **Reopen** in the page. If the task was removed from `index.html`, find `Archive/T<n>.json`, re-add the task to `index.html` with the **same `id`** and the archived fields, set `state: "REOPEN"` and put the new request in `reopenNote`. Never allocate a new ID and never decrement `nextId`.
- After reopening and working, update the task in `index.html` and refresh `Archive/T<n>.json` again.

## `archivedAt` and the Archive completed button

- Every task snapshot includes `checkpoint`, `attempts`, `failures`, `claimedAt`, `retryAfter`, `archivedAt` and the other task fields.
- When Copilot writes `Archive/T<n>.json` it sets the task's `archivedAt` in `index.html` to the same timestamp.
- The **Archive completed** button in `index.html` removes `DONE` / `CANCELLED` tasks from the board **only if `archivedAt` is set**; tasks not yet archived stay on the board and a warning is shown. The files in `Archive/T<n>.json` are never deleted — any archived task can be restored later with the **same ID** (state `REOPEN`, `reopenNote` has the new request).

## `Archive/index-snapshots/`

Before every write to `index.html` (agent or flow action), save a copy of the current file as `Archive/index-snapshots/index-YYYYMMDD-HHMMSS.html`. These snapshots are the rollback points if a JSON update is wrong or two writers conflict. Never delete them; restore by copying a snapshot back over `index.html`.
