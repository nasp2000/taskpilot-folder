# Prompts that work

Prompts are starting points; the templates in `index.html` (see `System/task_templates.md`) already compose the request for board tasks. Keep this file updated with prompts that give good results and say what each is for.

## Modes

- **Board task:** use the **New request** dialog in `index.html` (template + fields + preferred sites) — or paste `System/prompt_start.md`.
- **Drop-in:** put the input files and optionally a `request.txt` in the right `Work/<folder>/`; the detector wakes Copilot and Copilot creates/works the task. A good `request.txt`:

```
Task: <short title>
Do: <what to produce, in one or two lines>
Input: <file(s) in this folder>
Rules: follow Example/ in this folder; use System/templates/<template>; save the result in Done/<folder>/.
Criteria:
- <...>
- <...>
Notes: <anything else>
```

## Materials / flights / patents / standards / equipment

Select the matching template in **New request** (or write the request in `request.txt` clearly). Copilot must search the template's **Search first** sites in order before other sources and cite dates/URLs. Extra prompt lines that help:

- **Materials:** `Search Europages, Thomasnet, DirectIndustry and Alibaba first. Compare at least 3 suppliers with price basis, MOQ, lead time and certifications; mark unverified fields [unverified]. Save report + comparison .xlsx in Done/<folder>/.`
- **Flights:** `Search Google Flights, Skyscanner, Kayak first, then airline sites. List at least 3 real options with baggage, stops and the date/time prices were seen; recommend the best for the preferences and a cheaper alternative.`
- **Patents:** `Search Google Patents, Espacenet and WIPO Patentscope first. Table with number, title, applicant, date, legal status, link and relevance; highlight closest prior art and FTO red flags; add "not legal advice".`
- **Standards / compliance:** `Check EUR-Lex, the European Commission, ISO and IPQ first. Give current versions, why they apply, required documentation/tests, gaps and questions for a notified body. Not legal advice.`
- **Equipment:** `Search manufacturer datasheets, DirectIndustry and Europages first. Compare at least 2 models against each requirement with sources; recommend with trade-offs; flag missing data.`

## Inventory and Excel

- **Clean the inventory:** `Using System/templates/Inventory_blank.xlsx as layout and Work/<folder>/inventory.xlsx as source, list duplicate serial numbers, missing serial numbers and missing owners. Put the cleaned copy in Done/<folder>/inventory_cleaned.xlsx and add a "Changes" sheet.`
- **Counts by department/status:** `From Work/<folder>/inventory.xlsx, show how many machines there are by department and by status and list those without a serial number. Save a one-page report to Done/<folder>/T<n>_inventory_summary.docx.`
- **Photo to Excel:** `Use Work/<folder>/nameplate.jpg to read the machine plate. Append one row to the Inventory table in Done/<folder>/inventory.xlsx. Do not invent illegible characters: leave blank and list them in missing.`
- **Merge sheets:** `Combine the sheets in Work/<folder>/line1.xlsx and line2.xlsx into one table. Flag conflicting serial numbers; save Done/<folder>/T<n>_lines_combined.xlsx.`

## Data analysis and statistics (FreePlots)

Use the `data-stats` template (tools: `FreePlots, Excel`) — see `System/Skills/freeplots-mcp.md`.

- `Using FreePlots via its MCP (System/Software/FreePlots.exe), analyse Work/<folder>/<data.xlsx>: <question>. Inspect columns/rows/missing values first, run <method>, save chart/workbook and a short report in Done/<folder>/ with n, method, results, assumptions and limitations. Do not upload company data to external sites.`
- `Compute descriptive statistics and a capability analysis (Cp/Cpk) for <column> in Work/<folder>/<file>.xlsx. Check normality/outliers and state the assumption. Deliver Done/<folder>/T<n>_capability.docx + .png chart.`

## Documents and slides

- **Maintenance report:** `Using Work/<folder>/notes.txt and System/templates/Technical_Report.docx, write the maintenance report (fill all placeholders, keep template style) and save Done/<folder>/T<n>_maintenance_report.docx. List assumptions and sources.`
- **Procedure from notes:** select template **Procedure / maintenance instructions** or: `From Work/<folder>/notes.txt write a step-by-step procedure and preventive checklist using System/templates/Procedure.docx → Done/<folder>/T<n>_<name>_procedure.docx.`
- **Slides from a table:** `Create 6 slides from Work/<folder>/inventory.xlsx using System/templates/Machine_Deck.pptx (title, totals by department, status, critical machines, next actions, closing) → Done/<folder>/T<n>_<name>_deck.pptx.`
- **Monthly report:** `Turn Work/<folder>/inventory.xlsx into a monthly report: executive summary, summary table and chart by status → Done/<folder>/T<n>_monthly_report.docx + T<n>_monthly_data.xlsx.`

## Code and scripts

- **Script from a spec:** `Write a PowerShell 5.1 script for Windows that <...>. Save the script and README.md (usage, requirements, examples) under Done/<folder>/T<n>_<slug>/. Test what you can and state what was not tested.`
- **Fix/review script:** `Review Work/<folder>/script.ps1 for errors and unsafe commands. Save a fixed commented copy under Done/<folder>/T<n>_<slug>/script.ps1 and list changes in lastProgress.`
- **Excel helper:** `Use only native Windows tools (PowerShell 5.1 + the installed Excel COM, no Python or extra installs) to turn Work/<folder>/data.csv into an Excel workbook with columns <...>. Save the native script + README under Done/<folder>/T<n>_<slug>/ and the workbook in Done/<folder>/.`

## Reopen and drop-ins

- **Reopen:** click **Reopen** on a DONE/BLOCKED/CANCELLED task (or set state REOPEN), write what changed in `reopenNote`, then paste the queue prompt. If the task is no longer in the list, ask Copilot to restore it from `System/Archive/T<n>.json` with the same ID. **Delete** only removes unstarted `NEW` tasks; started ones are cancelled/reopened. **Rewrite** edits title/request/fields/criteria/state.
- **Reopen from archive:** `Restore task T<n> from System/Archive/T<n>.json into index.html with the same id and state REOPEN; reopenNote: "<what changed>". Work it following System/AGENT.md.`
- **Drop-in:** put files + `request.txt` in `Work/<folder>/` and run the Mode 2 prompt from `System/prompt_start.md` (or let Power Automate wake the agent).

## Weekly / Teams

- `Summarise index.html: active tasks with folders/requesters, blocked tasks with the exact question, recently done with output files. Propose the next runnable tasks by priority and parallel rule. Under 12 lines.`
- Teams replies: `Reply to <requester> in Teams: task T<n> is DONE — <one-line summary>; files: Done/<path>.` or `BLOCKED — exact question: <missing>`.

## Maintenance audit (weekly, settings.maintenance)

- `Run the weekly maintenance audit per System/AGENT.md and System/audits/README.md: review the past 7 days (tasks, checkpoints/failures, ledger vs Work/Done, instructions/examples, templates/sites, records, tools/skills, security, automation health), write System/audits/audit-YYYY-Www.md with errors and prioritised improvement proposals, update System/state/maintenance-state.json, add a Runs row Audit + log line. Propose only; do not change rules/settings yourself.`
- `Show me the top 3 proposals from the latest System/audits/audit-*.md and create board tasks for any I approve.`

## Images and photos

- `Using the images attached to this task (task.images) and Work/<folder>/photo.jpg, describe what is shown, compare the images and produce <report>. Save to Done/<folder>/T<n>_<slug>.docx.` (agent decompresses task.images to System/Temp/images/T<n>/, views them, embeds as needed.)
- `Use Work/<folder>/diagram.png as a visual reference from Example/: rebuild a clean diagram/table from it and note anything illegible instead of guessing.`
- If the runtime cannot view images: `BLOCKED — missing: "Cannot view image <name>; need a vision-capable runtime or OCR result."`
