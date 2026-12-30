# Skill — FreePlots MCP (data analysis and statistics)

- **Updated:** 2026-12-27 (setup)
- **When to use:** a task needs data analysis, statistics, charts or plots (template `data-stats`), and `FreePlots` is declared in the task's `tools` field.
- **Tools / sites:** `System/Software/FreePlots.exe` (on Windows) or `System/Software/FreePlots` (on Linux/RPi) — portable, not bundled: installed on first use by `System/scripts/Get-TaskPilotTools.cmd` / `.sh -Tool FreePlots` (see `System/Software/README.md`), Excel; local task files in `Work/<folder>/`. Never upload company data to external sites for this.

## What it is

FreePlots is a portable graphing/statistics application installed under `System/Software/` (`FreePlots.exe` on Windows, `FreePlots` on Linux/Raspberry Pi; the download helper installs the build for the current OS/arch and writes `System/Software/freeplots.json` with the exact executable path). It can be piloted headless through its built-in MCP adapter (same capabilities as the FreePlots `fp-mcp` server described in the FreePlots project docs):

- `<FreePlots path> --mcp` — MCP over stdio (for an MCP-capable client that launches the process).
- `<FreePlots path> --mcp-http 127.0.0.1:8767 --token <secret>` — MCP over local HTTP (for a client that can reach localhost on the same PC). Keep the token in an environment variable or a secret store — **never** in `index.html`, task fields, `System/Skills/` or logs.
- `<FreePlots path> --mcp-live` — drive the live UI (when a visible FreePlots window is wanted).

The MCP tools cover a headless session: stat sheets/columns, descriptive statistics, capability, control charts, Pareto, regression, hypothesis tests, plots and session/plot read-back (check the current tool list exposed by the server; tool names can evolve).

## Steps (task `data-stats`)

1. Confirm the task declares `FreePlots` in `tools` and that the parallel rule allows it (no other running task may use `FreePlots`). If the binary for this host is missing, run `System/scripts/Get-TaskPilotTools.cmd -Tool FreePlots` (Windows) or `System/scripts/Get-TaskPilotTools.sh -Tool FreePlots` (Linux/RPi) and read `System/Software/freeplots.json` for the executable path; never download from anywhere except the official GitHub release.
2. Copy the input workbook from `Work/<folder>/` to `System/Temp/` (never modify `Work/`). Keep the original name/columns trace.
3. Start a FreePlots session through MCP (`--mcp` on the same client, or `--mcp-http` if the runtime can reach localhost). If your Copilot runtime cannot connect to a local MCP server, say so in `missing` and mark the task `BLOCKED` with the exact question — do not silently upload data or fake results.
4. Import/open the data in FreePlots, inspect columns, row count and missing values; record them in the report.
5. Run the requested analysis (e.g. descriptive stats, capability Cp/Cpk, X̄/R or individuals chart, Pareto, regression, hypothesis test) and generate the plot/chart.
6. After the batch, read back the session and plot; export/save the working data or chart as `Done/<folder>/T<n>_<slug>.xlsx` (and `.png` if useful). Use `System/Temp/` for intermediates.
7. Write a short report from `System/templates/Technical_Report.docx` as `Done/<folder>/T<n>_<slug>.docx`: question, data columns/rows, method, results with numbers, chart, assumptions (normality, sample size, outliers, missing data), limitations and reproducible steps.
8. Record in `System/database/TaskPilot_Database.xlsx` (Runs + Deliverables), update the task JSON (`state`, `lastProgress`, `output`, `updatedAt`), refresh `System/Archive/T<n>.json`, and log in `System/logs/execution.md`.
9. Update this skill (or add a new one) with anything durable you learned: tool quirks, good chart choices, pitfalls.

## Pitfalls / lessons

- FreePlots needs its own slot: if two tasks declare `FreePlots`, the second waits (parallel rule).
- Do not drop rows or silently clean data; note missing values, blanks, outliers and unit problems first.
- A plot without the sample size/assumptions is not an answer: state n, the method and what the numbers mean.
- Keep company data local: only `Work/` inputs and `Done/` outputs; no external uploads.
- If a folder has its own instructions (`System/instructions/<folder>/instructions.md` built from `Work/<folder>/Example/`), they may add specific rules for this analysis — follow them too.
