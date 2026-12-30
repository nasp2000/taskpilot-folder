# Maintenance proposals — follow-up

Every improvement proposal from an audit gets an ID and is tracked here until closed. Copilot adds new rows after each audit and updates existing rows during the next audit (mark `Done` with evidence, `In progress`, or `Rejected` with the owner's reason). Never delete rows; never mark `Done` without evidence.

| ID | Found in | Priority | Proposal | Where | Status | Evidence / notes | Updated |
|---|---|---|---|---|---|---|---|
| (none yet) | | | | | | | |

- **ID:** `P-YYYY-Www-N` (N = 1,2,3… within that audit).
- **Priority:** High / Medium / Low.
- **Where:** rule (`System/AGENT.md`), template (`System/task_templates.json`), folder instruction, skill (`System/Skills/`), site/preferred sources, automation/script, settings, security, data.
- **Status:** `Open` (proposed, waiting for owner), `Approved` (owner approved, not done), `In progress`, `Done`, `Rejected`.
- Only the owner approves changes to rules/settings/templates/automations; Copilot may safely do housekeeping (logs rotation, snapshots organisation, Skills updates) and mark the linked proposal `Done` with the evidence path (e.g. `Done/...`, `System/Skills/...`, `System/logs/...`).
