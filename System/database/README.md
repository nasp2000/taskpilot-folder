# Database — views of what Copilot does

`TaskPilot_Database.xlsx` holds append-only **records/views** of Copilot's work. It is **not** the source of truth for Work file state (that is `System/state/work-ledger.json`) nor for tasks (that is `index.html`). The text log is `System/logs/execution.md` and task snapshots are `System/Archive/T<n>.json`.

Open the **Readme** sheet in the workbook for the quick rules. Tables (Excel Tables, so Power Automate can use *Add a row into a table*):

## `Runs` (table `tblRuns`)

One row per meaningful action.

| Column | Meaning |
|---|---|
| `Timestamp` | `YYYY-MM-DD HH:MM` local. |
| `Task` | `T<n>` (or folder name when there is no task yet). |
| `Action` | `Started`, `Progress`, `Done`, `Blocked`, `Reopened`, `Cancelled`, `Archived`, `Instructions`, `Skill`, `Audit`, `Note`. |
| `State After` | `NEW`, `STARTED`, `IN_PROGRESS`, `BLOCKED`, `DONE`, `REOPEN`, `CANCELLED`. |
| `Summary` | One or two factual lines: what was done / decided / asked (or checkpoint summary). |
| `Files` | Files written in `Done/` (relative paths, separated by `;`). |
| `Tools` | Tools/software used (comma-separated, e.g. `Excel, FreePlots`). |
| `Template` | Template id used (`materials`, `patents`, `data-stats`, `blank`, …). |
| `Folder` | Relative Work/Done folder (e.g. `SWs/Reports`). |
| `Requester` | Person who asked (name/email) when known. |
| `Agent` | `TaskPilot` (or the agent name). |

## `Deliverables` (table `tblDeliverables`)

One row per finished file in `Done/`: `Date`, `Task`, `File in Done` (relative to `Done/`), `Folder`, `Description`, `Requested By`.

## `Instructions` (table `tblInstructions`)

One row each time a folder skill is (re)built from examples: `Date`, `Folder`, `Instructions File`, `Examples Used`, `Summary` (include learning.json updated and the changed examples).

## `Skills` (table `tblSkills`)

One row each time a cross-folder reusable skill is created/updated in `System/Skills/`: `Date`, `Skill File`, `Learning`, `Task`. Per-folder example learning is recorded in `tblInstructions` + `System/instructions/<folder>/learning.json`, not here.

## `Lists`

Allowed values behind the dropdowns on `Runs` (`Action`, `State After`). Edit only if you also keep `System/AGENT.md` in sync.

## Rules

- **Append only** — no deletions or edits to history; corrections are a new `Note` row.
- Timestamp local `YYYY-MM-DD HH:MM`; one row per action. `Files` and `File in Done` are relative to `Done/`; use `;` between multiple files.
- **Never put secrets or sensitive personal data** in the database (no passwords, tokens, API keys, personal IDs). Use the company secret store; reference it by name only.
- The **Work ledger** (workspace tracking, fingerprints, outputs) is `System/state/work-ledger.json` — see `System/state/README.md`. Do not duplicate it in Excel as a live store; a `Work` report sheet may be generated from the JSON if you want a spreadsheet view.
- Power Automate can append to these tables with **Excel Online (Business) → Add a row into a table** using the table names above.
