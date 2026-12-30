# TaskPilot — first run and setup

Use this page the first time you show TaskPilot to Microsoft 365 Copilot or to a new admin/owner. It says what Copilot can do alone, what needs a human/admin, and the order to get everything working. The hands-on pilot is `System/PILOT.md`; tick boxes in `System/setup-status.md`.

**For the user:** at the root you only see `index.html`, `Work/`, `Done/` and `System/`. You only use `index.html`, put inputs in `Work/` and collect results from `Done/` — **`System/` is internal and you do not need to open or edit anything inside it** (Copilot and the watcher handle it).

## Short answer

- **Working the tasks and files:** yes — with read access to the folder and write actions for `Done/`, `System/Archive/`, `System/instructions/` (folder skills + `learning.json`), `System/state/work-ledger.json`, `System/Archive/index-snapshots/`, `System/database/`, `System/audits/`, `System/logs/` and `index.html`. Copilot can work board tasks, drop-ins, learn each folder's `Example/` into its own folder skill and relearn when examples change (before any work), resume from `checkpoint` on the next 30-minute call, archive, log, run the maintenance audit and notify.
- **Creating missing tenant automation by itself:** **not reliably.** Power Automate flows, a Copilot Studio agent, Teams/Lists, connector permissions and Copilot Credits are maker/admin actions. A Copilot shown the folder can read the docs, list what is missing, draft prompts/schemas/expressions and guide you — not provision tenant resources on its own. The **local Windows stack** (`System/scripts/TaskPilot.vbs` → hidden bridge + `index.html` → Task Scheduler tasks + watcher auto-paste + keep-awake, no admin, no Power Automate) runs on the synced PC and wakes Copilot automatically while the session is unlocked.
- **FreePlots MCP:** needs a local runtime that can launch `System/Software/FreePlots.exe --mcp` (or reach `--mcp-http` on localhost). Cloud-only Copilot cannot reach localhost; test separately or leave the task `BLOCKED`.

## Capability matrix

| Step | Copilot alone (folder access) | Needs human/admin |
|---|---|---|
| Read `System/AGENT.md`, `README.md`, `automations/*` and follow them | Yes | — |
| Board tasks, read `Work/` + `Example/`, write folder skill + `learning.json`, write `Done/` | Yes, if file actions exist | Verify write-back once |
| Drop-ins → create task, checkpoint/resume, ledger, Archive, Skills, DB, log | Yes, if file/Excel actions exist | Verify tool actions |
| Update `index.html` JSON | Only with a file-write action | Approve; snapshot before write |
| Weekly maintenance audit (`System/audits/`) | Yes, once triggered | Set days/time; approve proposals |
| Create Power Automate Flow A/B/M | Draft exact steps/prompts/expressions | **Maker/admin creates/connects** |
| Local automation — Windows (`TaskPilot.vbs` bridge, Task Scheduler) / Raspberry Pi-Linux (`TaskPilot.sh` bridge, PowerShell 7 + cron) | Can write/run the scripts if it has desktop/code tools | Windows: double-click `System\scripts\TaskPilot.vbs` once. RPi/Linux: `System/scripts/TaskPilot.sh`. Then Save settings in `index.html` (applies hidden per-user Task Scheduler tasks or tagged cron entries; no admin). The same Save can enable the boot network web page on port 8098 (`WEB_SERVER.md`). |
| Copilot Studio agent, Teams channel, Lists, permissions, Credits | Draft instructions/columns/columns/cards | **Admin/maker creates/publishes; admin enables Copilot Credits / Cowork / agents** |
| FreePlots MCP analysis | If runtime can reach MCP | Install/launch FreePlots on PC; token outside folder |
| Secrets/connectors/DLP | Must never handle secrets | Admin/owner |

## First contact prompt (paste into Copilot with the folder)

```
You are looking at the TaskPilot folder for the first time. Read in order:
1. System/SETUP.md, System/README.md, System/AGENT.md
2. System/setup-status.md (what is already checked)
3. System/PILOT.md and System/automations/POWER_AUTOMATE.md, WINDOWS_WATCHER.md, COPILOT_STUDIO.md, TEAMS.md
4. index.html (only JSON blocks id="taskpilot-tasks" and id="taskpilot-templates") and the Work/Done/System folders list

Then answer:
A. What is ready and what is missing for TaskPilot to run end to end (tasks, drop-ins, checkpoints/resume, ledger JSON, archive, maintenance audit, Teams notify)?
B. A numbered setup plan separating: (1) steps you can do yourself inside TaskPilot with your current tools/permissions; (2) steps needing a human or Microsoft 365 admin (Power Automate, Copilot Studio, Teams/Microsoft Lists, Copilot Credits, FreePlots MCP).
C. For each step, the acceptance test that proves it works.

Do not change/create/share/publish/enable anything yet. Do not touch settings or tenant resources without my explicit confirmation. If you cannot do a step here, say so and give the exact manual step.
```

Approve the folder-level steps only; tenant steps go to the admin/maker (or you follow the docs). Update `System/setup-status.md` as each passes.

## Ordered setup (with acceptance tests)

1. **Folder in the company tenant (one owner, one copy).** Put `TaskPilot/` in the **owner's OneDrive** (work account) — first deployment is one OneDrive, one user, independent copy. The owner's Copilot does the work. Test: the owner can open `index.html` and `Work/` and auto-save persists. Each additional user gets their own independent copy from the clean master (`System/CLONE.md`) with their own Copilot.
2. **Permissions and requesters (Teams, no OneDrive access).** Only the owner edits the folder (`System/`, `index.html`, `System/Archive/`, `Done/`). Other people do **not** need access to that OneDrive: invite them to a **Teams channel** (e.g. *TaskPilot Requests*) where they post requests/files; a flow copies them into the owner's `Work/Teams/<Sender>/<R-id>/` (`System/automations/TEAMS.md`). Test: a non-owner cannot edit `System/AGENT.md`; an invited Teams member can post in the channel. If they need their own Copilot/board, give them a clean copy in their OneDrive (`System/CLONE.md`).
3. **Local bridge, auto-save and Windows automation (recommended, no admin).** Double-click `System\scripts\TaskPilot.vbs` (hidden, no console); it opens the board from `http://127.0.0.1:47800/`, where auto-save writes `index.html` directly. Open **Copilot settings → Change**: the automation checkboxes are on by default; **Save settings** installs/updates hidden per-user Task Scheduler tasks `TaskPilot-Watch` (repeats every `everyMinutes`) and `TaskPilot-Awake` (invisible 1 px mouse nudge while idle) and enables automatic Copilot paste (Ctrl+V + Enter). Test: edit a task, wait 1 s, reopen file → change persisted; `Install-TaskPilotScheduler.ps1 -Status` shows both tasks; `watch.log` records triggers. To test the whole chain at once (even with a brand-new/just-edited Work file outside the schedule window), click **Run now** on the top settings card — it runs `TaskPilot-Watch.ps1 -Once -RunNow` immediately (skips the 30-min wait, schedule window, 15-min settle and cooldown). Without the bridge (plain `index.html` in Edge/Chrome), click **Save index.html** once and pick the file for auto-save; the watcher/Copilot still work with the page closed.
4. **Pilot (`System/PILOT.md`).** `parallelism: 1` (one task per run), 1 board task + 1 drop-in (use `System/pilot/` fixtures), scheduled detector (Flow B or watcher). Verify: `Done/` outputs with same subfolders, `index.html` DONE + output, `System/Archive/T<n>.json` + archivedAt, `System/Archive/index-snapshots/` snapshot, `System/state/work-ledger.json` Done (sha256 or Size/Modified + outputs), `System/Archive/state-snapshots/` before ledger write, DB rows, log; second scan skips unchanged files; checkpoint/resume drill works (fresh `checkpointReady: false` is skipped by the gate).
5. **Examples → folder skill (learn first).** Add a file in `Work/<folder>/Example/` → watcher lists it under LEARN FIRST with the changed file → Copilot views every example, rewrites `System/instructions/<folder>/instructions.md` (latest learning wins), updates `System/instructions/<folder>/learning.json` (sha256/size/modified), logs `Instructions`, and only then works → no Done copies of examples. Change an example file → detected again → relearned before work. Another folder's skill stays untouched (each folder independent).
6. **Detector.** Local Windows automation (recommended): `TaskPilot.vbs` → `index.html` settings → hidden Task Scheduler `TaskPilot-Watch` + automatic Copilot paste + keep-awake (or `TaskPilot-Watch.ps1 -Once -DryRun` first; Startup fallback if Task Scheduler is blocked). **Or** Power Automate Flow A (Work drop-in, debounced, schedule-aware) + Flow B (scheduled `everyMinutes`, gate on runnable tasks/pending Work/Example/maintenance; Checks schedule; default 1 agent call). Test open/closed schedule and silent gate; see `WINDOWS_WATCHER.md`.
7. **Copilot Studio agent.** Create `TaskPilot`, paste instructions from `COPILOT_STUDIO.md`, knowledge + OneDrive/SharePoint/Excel actions, publish to Teams. Run its tests.
8. **Teams invited users + notify (one OneDrive).** Create the team/channel (e.g. *TaskPilot Requests*), owner's channel intake flow → `Work/Teams/<Sender>/<R-id>/` + `request.txt` (`System/automations/TEAMS.md`), set `settings.notifyTeams`; optional Lists later (CSV templates). Test: an invited user with no OneDrive access posts a request/file in Teams → task title `<Name> — <title>`, `requester` filled, output in `Done/Teams/...`, Copilot replies in the thread on receipt and DONE/BLOCKED.
9. **Weekly maintenance audit + housekeeping.** In `index.html` → Copilot settings → Weekly maintenance audit: choose day(s) and time. Test with a due day/time and `lastAuditDate` != today: `System/audits/audit-YYYY-Www.md` written, `System/audits/INDEX.md` row, `System/audits/FOLLOW-UP.md` proposals, `maintenance-state.json` updated, `Audit` row + log, second scan same day not due; catch-up when `lastAuditDate` is older than 7 days; `Maintain-TaskPilot.ps1 -DryRun` reports sizes and rotates/moves old logs/snapshots (`System/logs/archive/`, `YYYY-MM/`). Proposals only; rules unchanged.
10. **Optional FreePlots MCP.** Verify runtime can start `System/Software/FreePlots.exe --mcp` or reach `--mcp-http 127.0.0.1:8767`; run a `data-stats` test; otherwise keep FreePlots out of `tools` or expect `BLOCKED`.
11. **Parallelism.** Stay `parallelism: 1` until write-back, auto-save, checkpoint/resume and single-writer are proven; only then try 2 with different folders/tools.
