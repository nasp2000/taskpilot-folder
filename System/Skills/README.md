# Skills — reusable learnings

Copilot's long-term memory for cross-folder know-how. **Folder learning from `Example/` lives in the folder skill** (`System/instructions/<folder>/instructions.md` + `learning.json`) — one independent skill per Work folder, rebuilt before work when examples change. **Skills here** are reusable know-how that applies across tasks, folders and tools (tools, sources, pitfalls, prompts that worked). The structured action history is in `System/database/TaskPilot_Database.xlsx` and the per-task snapshots are in `System/Archive/T<n>.json`.

## When to use

- **Before working:** the folder skill for the task's folder (`System/instructions/<folder>/instructions.md`; if examples changed, relearn first — `System/AGENT.md` §6) and any skill here matching the task's tools, template, websites or folder; read and follow them.
- **After working:** if you learned something reusable across folders (a source that worked or failed, a tool trick, an MCP command, a mistake to avoid, a reusable prompt), write or update a skill file. Also add a row to the **Skills** sheet in `System/database/TaskPilot_Database.xlsx` and a line in `System/logs/execution.md` if it was part of a task.
- Do **not** put secrets, passwords, tokens, API keys or personal/confidential raw data in skills. Reference paths (e.g. `Done/SWs/...`) instead.
- Do **not** duplicate what already belongs in `System/AGENT.md` (global rules), `System/instructions/<folder>/instructions.md` (folder skill learned from that folder's examples) or `System/task_templates.md` (task templates). Link to them.
- Never put folder-specific example learning here: each `Work/<folder>/Example/` owns its own folder skill under `System/instructions/<folder>/`, independent from every other folder.
- Prefer updating an existing skill over creating a near-duplicate. Delete nothing; mark a skill superseded with a line at the top if needed.

## File naming and format

One skill per file: `System/Skills/<short-slug>.md` (lowercase, hyphens, ASCII). Start from this template:

```markdown
# Skill — <name>

- **Updated:** YYYY-MM-DD (by <agent/user>)
- **When to use:** one or two lines
- **Tools / sites:** e.g. FreePlots MCP, Excel; https://...
- **Steps:**
  1. ...
  2. ...
- **Pitfalls / lessons:**
  - ...
- **Evidence:** T<n>, Done/<path>, or the source that proves it
```

Keep it short and actionable. Add one skill file per durable lesson; link related skills. The current seed skill is `freeplots-mcp.md`.
