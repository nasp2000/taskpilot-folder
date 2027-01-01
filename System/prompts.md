# Prompts that work

Starting points; templates in `System/index.html` (`System/task_templates.md`) compose board requests. Keep working prompts here.

## Modes

- **Board:** **New request** in `System/index.html` or paste `System/prompt_start.md`.
- **Drop-in:** input files + optional `request.txt` in `Work/<folder>/`; detector wakes Copilot. Good `request.txt`: `Task: ... / Input: ... / Rules: follow Example/ in this folder; use System/templates/<template>; save in Done/<folder>/ / Output: ... / Constraints / Notes`.

## Common prompts

- **Search templates:** search "Search first" sites in order; cite dates/URLs; mark unverified `[unverified]`; no invented prices/data.
- **Inventory:** use `System/templates/Inventory_blank.xlsx`; clean duplicates/missing serials/owners → `Done/<folder>/inventory_cleaned.xlsx` + "Changes" sheet; counts by dept/status → `T<n>_inventory_summary.docx`; photo `nameplate.jpg` append row without inventing chars; merge `line1.xlsx`/`line2.xlsx` flag conflicts.
- **FreePlots (`data-stats`, `System/Skills/freeplots-mcp.md`):** `Using FreePlots MCP (System/Software/FreePlots.exe) analyse Work/<folder>/<data.xlsx>: <question>. Inspect columns/rows/missing first, run <method>, save chart/workbook + report in Done/<folder>/ with n, method, results, assumptions, limitations. No external upload.`
- **Docs/slides:** reports `System/templates/Technical_Report.docx`, procedures `Procedure.docx`, decks `Machine_Deck.pptx`; outputs `Done/<folder>/T<n>_*`; no placeholders; list sources.
- **Code:** PowerShell 5.1 script + README in `Done/<folder>/T<n>_<slug>/`; state untested parts.
- **Reopen:** **Reopen** on DONE/BLOCKED/CANCELLED (or state `REOPEN`) + `reopenNote`, then queue prompt; not listed → restore `System/Archive/T<n>.json` same ID. **Delete** only unstarted `NEW`; **Rewrite** edits title/request/fields/criteria/state.
- **Summary:** return a short DONE/BLOCKED message (`T<n>`, summary, `Done/<path>` or exact missing question); external delivery is handled by the agent/orchestrator.
- **Audit:** per `System/AGENT.md` + `System/audits/README.md`; `System/audits/audit-YYYY-Www.md`, update `System/state/maintenance-state.json`, Runs row `Audit` + log; propose only.
- **Images:** `task.images` + `Work/<folder>/photo.jpg` → `Done/<folder>/T<n>_<slug>.docx` (decompress to `System/Temp/images/T<n>/`); `Example/` `diagram.png` rebuild; cannot view → `BLOCKED — missing: "Cannot view image <name>; need vision-capable runtime or OCR result."`
