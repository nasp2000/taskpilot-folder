# 3-week plan — getting value from M365 Copilot ($30/month)

> Historical plan kept for reference. The live structure of this project is described in `System/README.md` (root: `index.html`, `Work/`, `Done/`, `System/`; Temp/Archive/Skills/Software live inside `System/`).

Your pattern: machines in the field, PC only for documentation. Three weeks, ~20 min per week.

**0. Prepare (30 min, once)**
- OneDrive: create the folders needed — Projects / Inventories / Reports / Templates (this TaskPilot folder already provides them: `Work/` for inputs, `Done/` for finished output, `System/templates/` for templates).
- Inventory in Excel as a Table (Ctrl+T), columns: ID | Description | Make/Model | Serial number | Location | Department | Status | Acquisition date | Owner | Notes.
- Validation lists (Status: Working / Under maintenance / Retired; Department) and filter on row 1.

**Week 1 — inventory and capture**
- Photo of the machine plate -> Excel "Insert > Data > From Picture" (do not type the serial number).
- Microsoft Forms on the phone (machine, status, notes, photo) -> Power Automate creates the row in the table.
- Ask Copilot: "clean duplicates", "how many machines per department", "list the ones without a serial number".

**Week 2 — documentation / PowerPoint**
- PPT template (title, machine photo, data, status) and then "create 6 slides from this table".
- Monthly report: "turn this table into a report with a summary table and a chart by status".
- Procedure: "from these intervention notes, write a step-by-step procedure and preventive maintenance checklist".

**Week 3 — automate**
- Power Automate: weekly recurrence (inventory report) or daily (email/Teams briefing) -> Teams/email.
- Copilot Studio agent: Instructions (rules/language/format) + Knowledge (Inventories folder) + trigger (e.g. new file in SharePoint) -> notifies in Teams.
- Costs: Chat/Word/Excel/PPT/Outlook = included in the licence (fair use). Cowork/Code/agents = Copilot Credits (default 4,000/user/month; the admin has to enable them).

**Golden rules**: tables first, prompts second; always review numbers and serial numbers; no secrets in chat; keep the prompts that work in a document (`System/prompts.md`).

If you want, I will create the Excel templates (inventory with validations) and PowerPoint — tell me the fields and the departments.
