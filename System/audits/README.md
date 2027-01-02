# Weekly maintenance audits

Per `settings.maintenance: {enabled, days, time}` (`System/index.html` → **Copilot settings → Weekly maintenance audit**), `System/scripts/Maintain-TaskPilot.ps1` runs automatically in the watcher and writes a deterministic `System/audits/audit-YYYY-Www.md` (ISO week e.g. `audit-2026-W53.md`), updates `INDEX.md`, `maintenance-state.json` and `execution.md` without an LLM. LLM audits remain optional manual work.

## Trigger
- `enabled`; local time ≥ `time`; schedule open; weekday in `days` with `lastAuditDate` != today, or catch-up (`lastAuditDate` >7 days) next open scan after `time`.
- Detector: Flows B/M or watcher.
- Success updates `System/state/maintenance-state.json`: `{ "lastAuditDate": "YYYY-MM-DD", "lastAuditWeek": "YYYY-Www", "updated": "YYYY-MM-DD HH:MM" }`.

## Audit checks
1. Tasks: DONE/BLOCKED/CANCELLED/REOPEN in `System/index.html`, unanswered blocks, failures/retries/stale claims/stuck IN_PROGRESS, reopened, runs/task, checkpoints.
2. Ledger: missing `Done/` outputs, unchanged reprocessed, `Done/` not in ledger, long-pending Work, metadata mismatch (`System/state/work-ledger.json`).
3. Examples/instructions: `Example/` missing/stale `System/instructions/<folder>/instructions.md`; missing examples; edits.
4. Templates/sites: questions/failed searches, missing `defaultFolder`, access, defaults.
5. Records: gaps in `System/Archive/T<n>.json`, `System/Archive/index-snapshots/`, `Runs`/`Deliverables`/`Instructions`/`Skills`, `System/logs/execution.md`; missing `archivedAt`; DB/log mismatch.
6. Tools/skills: FreePlots MCP failures, conflicts/blocks, stale/missing skills, unwritten learnings.
7. Security: suspicious-content blocks, secret exposure, unusual access/notifications.
8. Automation: narrow schedules, `everyMinutes`/credits, conflicts, stale timeout, watcher logs and external notification settings.

## Report format
```markdown
# TaskPilot weekly audit — YYYY-Www
- Audited on: YYYY-MM-DD HH:MM (local)
- Period: YYYY-MM-DD to YYYY-MM-DD
- Tasks: X done, Y blocked, Z cancelled, N in progress, F retries/failures
## Summary
(3–5 lines)
## What went well
- ...
## Errors / incidents detected
- [severity] <what happened> | task T<n> or file | evidence (path/log/DB) | impact
## Improvement proposals (prioritised)
1. [High] <proposal> — why, where (rule/template/site/skill/automation), expected benefit, suggested test
2. ...
## Actions taken
- (only safe/housekeeping: state file updated, Skills updated, DB Runs row added, log line; no rule/settings changes)
```
Rules: audit never changes `System/AGENT.md`, settings, automations, templates, folder instructions or deletes files; only proposes. Append `Runs` Action `Audit` (Task `maintenance` or `-`) + `System/logs/execution.md` line (`folder maintenance`).

## Paths and steps
Report `System/audits/audit-YYYY-Www.md`; index `System/audits/INDEX.md` (one row/audit); proposals `System/audits/FOLLOW-UP.md`; state `System/state/maintenance-state.json` (`lastAuditDate`, `lastAuditWeek`, `lastAuditReport`, `openFollowUps`, `updated`); archived logs `System/logs/archive/execution-YYYY-MM.md`, `watch-YYYY-MM.log`; old snapshots `System/Archive/state-snapshots/YYYY-MM/`.
Steps: (1) report; (2) `INDEX.md` row; (3) `FOLLOW-UP.md` `Open` (`P-YYYY-Www-N`), refresh earlier; (4) `maintenance-state.json`; (5) `Runs` `Audit` + log line.

## Size control
Thresholds (`System/scripts/Maintain-TaskPilot.ps1 -DryRun` / Windows watcher):

| Item | Threshold | Action |
|---|---|---|
| `System/logs/execution.md` | > 256 KB | `System/logs/archive/execution-YYYY-MM.md`; fresh log |
| `System/logs/watch.log` | > 1 MB | `System/logs/archive/watch-YYYY-MM.log` |
| `System/Archive/index-snapshots/` | > 40 files | oldest → `.../YYYY-MM/` (keep 40) |
| `System/Archive/state-snapshots/` | > 60 files | oldest → `.../YYYY-MM/` |
| `System/index.html` | > 2 MB | propose Archive completed/clean or remove old images (owner) |
| `System/database/TaskPilot_Database.xlsx` | > 5 MB | propose archive/cleanup (owner) |
| `System/` w/o `System/Software/` | > 25 MB | report big files + retention (owner) |
| `System/Software/` | info | optional user tools only (`FreePlots.exe`); automation/gen need none (Windows+Office) |
| `System/logs/` total | > 5 MB | review archives; retention proposal |
| `System/Temp/` | > 50 MB | list big/old; no open checkpoint refs |

Report **Size & organisation**: sizes of `System/index.html`, database, `System/logs`, `System/`, `System/Archive/`, `System/Temp/`; moved items; stray `System/` files (`.tmp`, `.bak`, duplicates); proposals. May rotate logs/move snapshots/update Skills; never delete user data or change rules/settings without approval.