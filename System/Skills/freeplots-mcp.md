# Skill — FreePlots MCP (data analysis and statistics)

- **Tools / sites:** `System/Software/FreePlots.exe` (Windows) / `System/Software/FreePlots` (Linux/RPi), portable/not bundled, first-use install `System/scripts/Get-TaskPilotTools.cmd`/`.sh -Tool FreePlots` (`System/Software/README.md`); Excel; `Work/<folder>/`. Never upload company data externally.
- **Updated:** 2026-12-27 (setup); **When to use:** data analysis/statistics/charts/plots (template `data-stats`) and `FreePlots` in `tools`.

## MCP
`freeplots.json` = executable; app under `System/Software/`. Modes: `<path> --mcp` (stdio); `--mcp-http 127.0.0.1:8767 --token <secret>` (local HTTP; token env/secret store — **never** in `System/index.html`, task fields, `System/Skills/` or logs); `--mcp-live` (UI). Tools: stat sheets/columns, descriptive stats, capability, control charts, Pareto, regression, hypothesis tests, plots, session/plot read-back.

## Steps (`data-stats`)
1. Confirm `FreePlots` in task `tools` + parallel rule (single slot). Missing binary → `System/scripts/Get-TaskPilotTools.cmd -Tool FreePlots` (Windows) / `System/scripts/Get-TaskPilotTools.sh -Tool FreePlots` (Linux/RPi); read `System/Software/freeplots.json`; official GitHub release only.
2. Copy workbook `Work/<folder>/` → `System/Temp/` (never modify `Work/`); keep name/columns trace.
3. Start session via MCP (`--mcp`/`--mcp-http` if localhost reachable). No connection → `missing`, task `BLOCKED` with exact question — never upload data/fake results.
4. Import/open; inspect columns, rows, missing values; record in report.
5. Run analysis (descriptive stats, capability Cp/Cpk, X̄/R or individuals chart, Pareto, regression, hypothesis test) + plot/chart.
6. Read back session/plot; save data/chart `Done/<folder>/T<n>_<slug>.xlsx` (+ `.png`); intermediates `System/Temp/`.
7. Report `System/templates/Technical_Report.docx` → `Done/<folder>/T<n>_<slug>.docx`: question, columns/rows, method, numeric results, chart, assumptions (normality, sample size, outliers, missing data), limitations, steps.
8. Record `System/database/TaskPilot_Database.xlsx` (Runs + Deliverables), update task JSON (`state`, `lastProgress`, `output`, `updatedAt`), refresh `System/Archive/T<n>.json`, log `System/logs/execution.md`.
9. Update this skill.

## Pitfalls
Single-slot (second `FreePlots` task waits); don't drop rows/silently clean data — note missing values, blanks, outliers, units; plot without n/assumptions isn't an answer (state n, method, meaning); company data local (`Work/` in, `Done/` out); follow `System/instructions/<folder>/instructions.md` too.
