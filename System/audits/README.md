# Weekly maintenance audits

On the days and time chosen in `index.html` → **Copilot settings → Weekly maintenance audit** (stored in `settings.maintenance: {enabled, days, time}`), Copilot audits the week and writes one report here:

`System/audits/audit-YYYY-Www.md` (ISO year/week, e.g. `audit-2026-W53.md`; include the audit date/time in the report).

## When it runs

- `settings.maintenance.enabled` is true; current local time is at/after `settings.maintenance.time`; the schedule is open; and either today's local weekday is in `settings.maintenance.days` with `lastAuditDate` != today, or **catch-up** applies: `lastAuditDate` is older than 7 days (missed audit runs on the next open scan after `time`).
- The detector (Power Automate Flow B/Flow M or the local Windows watcher) includes the maintenance audit as pending work so it wakes Copilot even when there are no tasks.
- After a successful audit Copilot updates `System/state/maintenance-state.json`: `{ "lastAuditDate": "YYYY-MM-DD", "lastAuditWeek": "YYYY-Www", "updated": "YYYY-MM-DD HH:MM" }`.

## What the audit checks

1. **Tasks and outcomes:** DONE/BLOCKED/CANCELLED/REOPEN in `index.html`; blocked questions still unanswered; failures, retries, stale claims, tasks stuck in IN_PROGRESS; reopened tasks; runs per task and checkpoint quality.
2. **Work ledger vs reality:** `System/state/work-ledger.json` entries whose outputs are missing in `Done/`; unchanged files reprocessed; files in `Done/` not in the ledger; Work files pending too long; metadata mismatches.
3. **Examples and instructions:** folders with `Example/` but missing/stale `System/instructions/<folder>/instructions.md`; missing examples for folders that failed; instructions edits needed.
4. **Templates and sites:** templates whose fields/sites caused questions or failed searches; missing `defaultFolder`; site access problems; template defaults to adjust.
5. **Record keeping:** gaps in `System/Archive/T<n>.json`, `System/Archive/index-snapshots/`, `Runs`/`Deliverables`/`Instructions`/`Skills` rows, `System/logs/execution.md`; archive files without `archivedAt`; DB/log mismatches.
6. **Tools and skills:** FreePlots MCP failures, tools conflicts/blocks, stale or missing skills, good reusable learnings not yet written to `System/Skills/`.
7. **Security:** suspicious-content blocks, secret exposure risks, unusual access/notifications; anything to tighten.
8. **Automation health:** schedule windows too narrow, `everyMinutes`/credits balance, parallelism conflicts, stale timeout too short/long, failures in the watcher/flow logs, Teams notification issues.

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

Rules: the audit **does not change** `System/AGENT.md`, settings, automations, templates or folder instructions by itself; it proposes improvements for the owner to approve. It must **not delete** files. Append a `Runs` row with Action `Audit` (Task `maintenance` or `-`), and a line in `System/logs/execution.md` (`folder maintenance`). If `settings.notifyTeams` is on, send the short summary to the owner/channel on Teams (or include the message in the reply for the flow).

## Where the audit and its follow-up live (authoritative paths)

| What | Path |
|---|---|
| Audit report | `System/audits/audit-YYYY-Www.md` |
| Audit index (one row per audit) | `System/audits/INDEX.md` |
| Improvement proposals and their status | `System/audits/FOLLOW-UP.md` |
| Last audit state / trigger data | `System/state/maintenance-state.json` (`lastAuditDate`, `lastAuditWeek`, `lastAuditReport`, `openFollowUps`, `updated`) |
| Rotated logs (housekeeping) | `System/logs/archive/execution-YYYY-MM.md`, `watch-YYYY-MM.log` |
| Old state snapshots | `System/Archive/state-snapshots/YYYY-MM/` |

The audit steps are: (1) write `audit-YYYY-Www.md`; (2) append a row to `INDEX.md`; (3) add each proposal to `FOLLOW-UP.md` as `Open` (`P-YYYY-Www-N`) and refresh the status of earlier rows; (4) update `maintenance-state.json`; (5) append the `Runs` row with Action `Audit` and the `execution.md` line (`folder maintenance`); (6) short Teams summary if `notifyTeams`.

## Size control and organisation (logs / System files)

Thresholds and safe housekeeping (also run deterministically by `System/scripts/Maintain-TaskPilot.ps1 -DryRun` / automatically by the Windows watcher when an audit is due):

| Item | Threshold | Action |
|---|---|---|
| `System/logs/execution.md` | > 256 KB | rotate to `System/logs/archive/execution-YYYY-MM.md`, start a fresh log |
| `System/logs/watch.log` | > 1 MB | rotate to `System/logs/archive/watch-YYYY-MM.log` |
| `System/Archive/index-snapshots/` | > 40 files | move oldest to `System/Archive/index-snapshots/YYYY-MM/` (keep newest 40) |
| `System/Archive/state-snapshots/` | > 60 files | move oldest to `System/Archive/state-snapshots/YYYY-MM/` |
| `index.html` | > 2 MB | propose Archive completed / clean tasks or remove old task images (owner decides) |
| `System/database/TaskPilot_Database.xlsx` | > 5 MB | propose archive/cleanup (owner decides) |
| `System/` without `System/Software/` | > 25 MB | report/heavy files and propose retention (owner decides) |
| `System/Software/` | informational | optional user tools only (`FreePlots.exe`); automation/gen scripts need no tools here (native Windows + Microsoft Office) |
| `System/logs/` total | > 5 MB | review archives; propose retention |
| `System/Temp/` | > 50 MB | list big/old files; check no open checkpoint references them before cleanup |

The maintenance audit report must include a **Size & organisation** section with the current sizes of `index.html`, the database, `System/logs`, `System/`, `System/Archive/` and `System/Temp/`, what was rotated/moved, stray files in `System/` (`.tmp`, `.bak`, duplicates), and any proposal for the owner. Copilot may rotate logs/move old snapshots into month folders/update Skills; it must not delete user data or change rules/settings without approval.
