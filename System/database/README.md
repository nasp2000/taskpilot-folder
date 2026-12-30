# Database — views of what Copilot does

`TaskPilot_Database.xlsx` = append-only **records/views**; not source of truth for Work state (`System/state/work-ledger.json`) or tasks (`System/index.html`). Text log `System/logs/execution.md`; snapshots `System/Archive/T<n>.json`. Tables (Power Automate *Add a row into a table*):

**`Runs` (`tblRuns`)** — one row per action: `Timestamp` (`YYYY-MM-DD HH:MM` local); `Task` (`T<n>` or folder); `Action` (`Started`, `Progress`, `Done`, `Blocked`, `Reopened`, `Cancelled`, `Archived`, `Instructions`, `Skill`, `Audit`, `Note`); `State After` (`NEW`, `STARTED`, `IN_PROGRESS`, `BLOCKED`, `DONE`, `REOPEN`, `CANCELLED`); `Summary` (1–2 factual lines/checkpoint); `Files` (`Done/` rel., `;`-separated); `Tools` (`Excel, FreePlots`, comma-separated); `Template` (`materials`, `patents`, `data-stats`, `blank`, …); `Folder` (rel. Work/Done, e.g. `SWs/Reports`); `Requester` (name/email); `Agent` (`TaskPilot` or name).

- **`Deliverables` (`tblDeliverables`):** one row/finished `Done/` file — `Date`, `Task`, `File in Done`, `Folder`, `Description`, `Requested By`.
- **`Instructions` (`tblInstructions`):** one row/folder skill (re)build — `Date`, `Folder`, `Instructions File`, `Examples Used`, `Summary` (incl. learning.json update + changed examples).
- **`Skills` (`tblSkills`):** one row/cross-folder skill in `System/Skills/` — `Date`, `Skill File`, `Learning`, `Task`; per-folder learning → `tblInstructions` + `learning.json`.
- **`Lists`:** dropdown values for `Runs` (`Action`, `State After`); edit only if `System/AGENT.md` syncs.

Rules: append only (corrections = `Note` row); local `YYYY-MM-DD HH:MM`; `Files`/`File in Done` rel. `Done/`, `;` between files; **never** secrets/sensitive personal data (passwords/tokens/API keys/personal IDs; company secret store by name); Work ledger `System/state/work-ledger.json` (no live duplicate; optional `Work` report sheet); Power Automate appends via **Excel Online (Business) → Add a row into a table** with these names.
