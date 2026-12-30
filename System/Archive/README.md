# Archive — every task kept for later

One snapshot per task for later find/reopen, even after finish/removal from `index.html`. `Archive/T<n>.json` — one per task ID:
```json
{ "archivedAt": "2026-12-27 23:40", "task": {
  "id": "T1", "title": "Source 316L sheet", "template": "materials",
  "state": "DONE", "type": "DOC", "folder": "SWs", "tools": "Web search, Excel",
  "requester": "Ana Silva (ana.silva@company.com)",
  "fields": { "material": "316L stainless steel sheet 2 mm" },
  "sites": ["Europages — https://www.europages.co.uk/"],
  "notes": "", "priority": "Normal", "notBefore": "", "request": "...",
  "criteria": "...", "reopenNote": "", "output": "SWs/T1_material_sourcing.docx",
  "lastProgress": "...", "missing": "", "createdAt": "2026-12-27",
  "updatedAt": "2026-12-27 23:40" } }
```
- Write/refresh `Archive/T<n>.json` whenever working a task or state changes; exists for every touched task, always on `DONE`/`CANCELLED`. `task` = complete `index.html` snapshot; never drop template, fields, sites, request, criteria, output, reopen note.
- Never delete archive files or reuse ID; worked again → overwrite newer state, same ID.
- **Reopening:** still in `index.html` → user/Teams sets `REOPEN` + new `reopenNote` (**Reopen**). Removed → find `Archive/T<n>.json`, re-add with **same `id`** + archived fields, `state: "REOPEN"`, request in `reopenNote`; never new ID/decrement `nextId`. Then update `index.html` + archive.
- Snapshots include `checkpoint`, `attempts`, `failures`, `claimedAt`, `retryAfter`, `archivedAt` + other fields; writing archive sets `archivedAt` in `index.html` same timestamp.
- **Archive completed** removes `DONE`/`CANCELLED` from board **only if `archivedAt` set**; others stay with warning. Archive never deleted — restore with **same ID** (`REOPEN`, new request in `reopenNote`).
- `Archive/index-snapshots/`: before every `index.html` write (agent/flow), copy current to `index-YYYYMMDD-HHMMSS.html` (rollback; never delete; restore by copying back).
