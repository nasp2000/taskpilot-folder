# Task templates (reference)

`System/task_templates.json` is the **single source** for the templates. `System/scripts/sync_templates.ps1` embeds it into `index.html` (block `taskpilot-templates`) so the page works offline; edit the JSON, then run `powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\sync_templates.ps1`. The New request dialog prefills fields, preferred sites, **default folder**, type and tools from the template; you can edit fields/sites per task.

Every template with fields marks empty ones as `[Field label]` in the request; Copilot must ask for them (state `BLOCKED`, `missing` = exact question) instead of inventing values. Copilot always searches the task's **Search first** list in order before any other source and records the date/time for prices and web facts.

| Template id | Name | Type | Default tools | Default folder | Fields | Search first (default) |
|---|---|---|---|---|---|---|
| `materials` | Material sourcing | DOC | Web search, Excel | Search | Material / component; Specifications; Quantity / frequency; Constraints | Europages, Thomasnet, DirectIndustry, Alibaba, official manufacturer/distributor sites |
| `flights` | Flight search | DOC | Web search | Travel | Origin; Destination; Dates; Passengers; Preferences | Google Flights, Skyscanner, Kayak, airline booking page |
| `patents` | Patent search | DOC | Web search | Search | Topic / invention; Keywords / CPC classes; Scope; Jurisdictions; Period | Google Patents, Espacenet, Patentscope, INPI Portugal |
| `standards` | Standards & compliance check | DOC | Web search | Search | Product / process / market; Requirement to check; Region | EUR-Lex, European Commission, ISO, IPQ Portugal, regulator/notified body |
| `equipment` | Equipment / datasheet comparison | DOC | Web search, Excel | Search | Equipment to compare; Application & requirements; Shortlist; Constraints | Manufacturer official datasheets, DirectIndustry, Europages, local/EU distributors |
| `data-stats` | Data analysis & statistics (FreePlots) | DOC | FreePlots, Excel | Excel | Data file; Question to answer; Analysis method | Local files in `Work/<folder>/` first (no external upload); `System/Software/FreePlots.exe` (`--mcp`) / assistant guide |
| `procedure` | Procedure / maintenance instructions | DOC | Word | (choose) | Equipment / task; Notes / source material; Audience; Safety requirements | Source files in `Work/<folder>/`, `System/templates/Procedure.docx`, manufacturer manual / official safety documents |
| `datasheet-extract` | Datasheet / spec extraction | DOC | Excel, Web search | Search | Part/series; Datasheet file(s); Key parameters; Notes | Local datasheets, manufacturer pages/datasheets, distributor pages (Mouser, DigiKey, Farnell, RS, TME) |
| `cross-reference` | Component cross-reference | DOC | Web search, Excel | Search | Target part/spec; Must-match requirements; Constraints/preferences; Quantity/application | Local datasheets, manufacturer datasheets/cross-reference tools, distributors |
| `electrical-test` | Electrical test / QC summary | DOC | Excel, FreePlots | Excel | Test data file; Spec limits; Lot/batch/shift; Pass/fail rules | Local test file + internal spec first; FreePlots/Excel local (no external upload) |
| `spc` | Process capability / SPC | DOC | FreePlots, Excel | Excel | Data file; Parameter; Spec limits/target; Subgroup/sample size/time; Chart/method | Local data file first; FreePlots MCP / System/Skills/freeplots-mcp.md; Excel fallback |
| `failure-analysis` | Failure analysis / 8D | DOC | Word, Excel | Search | Part/model/lot; Failure description; Quantity affected; Evidence available; Containment/urgency | Local files (tests, photos, reports) first; manufacturer/supplier tech docs; internal FMEA if provided |
| `customer-spec-review` | Customer specification review (requires approval before DONE) | DOC | Excel, Word | Search | Customer/project; Customer spec file/message; Our product/datasheet; Application/conditions | Local customer spec + our datasheet first; internal test docs; referenced standards only |
| `tech-research` | Capacitor technology / market research | DOC | Web search, Word | Search | Topic/question; Scope/region/horizon; Decision supported | Manufacturer tech notes (TDK, Vishay, YAGEO/KEMET, Panasonic, Nichicon, Murata, Würth); IEC 60384; IEEE/papers; local files |
| `rfq-compare` | RFQ / supplier quote comparison | DOC | Excel, Web search | Search | Item; Specs & quantity; Required docs/certifications; Quotes/files | Quotes in Work/<folder>/ first; supplier pages/approved list; directories if needed |
| `deck` | Presentation deck from data | DOC | PowerPoint, Excel | PowerPoint | Source files; Audience/purpose; Outline/messages; Slide count | Local source files first; System/templates/Machine_Deck.pptx; previous Done/PowerPoint decks |
| `blank` | Blank (custom request) | DOC | — | (choose) | Free-text Request field | — |

## Expected outputs and criteria

- **materials** — `Done/<folder>/T<n>_material_sourcing.docx` + `Done/<folder>/T<n>_material_sourcing.xlsx`; at least 3 suppliers with links, comparison table (price, MOQ, lead time, certifications), top 2 recommendation, unverified values marked `[unverified]`; no invented prices.
- **flights** — `Done/<folder>/T<n>_flights.docx`; at least 3 real options with airline, flight numbers, dates/times, duration, stops, fare type, baggage, price and source, dated when seen; best option for preferences + cheaper flexible alternative.
- **patents** — `Done/<folder>/T<n>_patent_search.docx` (optional `.xlsx` list); relevant patents with number, title, applicant/inventor, date, legal status, link, relevance note; themes and closest prior art; FTO red flags; "not legal advice" note.
- **standards** — `Done/<folder>/T<n>_compliance_check.docx`; applicable standards/regulations with current version, official source and why they apply; documentation/tests summary; gaps and questions for a notified body/consultant; "not legal advice".
- **equipment** — `Done/<folder>/T<n>_equipment_comparison.docx` + `.xlsx`; at least 2 models compared against each requirement with sources; recommendation with trade-offs; missing data flagged.
- **data-stats** — report `Done/<folder>/T<n>_<slug>.docx` + workbook/chart `Done/<folder>/T<n>_<slug>.xlsx`/`.png`; uses the declared tool; columns, n, method, numbers, chart, assumptions (normality, outliers, missing data) and reproducible steps stated. See `System/Skills/freeplots-mcp.md`.
- **procedure** — `Done/<folder>/T<n>_<name>_procedure.docx` using `System/templates/Procedure.docx`; one action per step, safety and final checks, no leftover placeholders, assumptions/sources listed.
- **datasheet-extract** — `T<n>_datasheet_extract.xlsx` (one row per part: dielectric, C, Ur, tolerance, ESR/DF, ESL, ripple, temp range, lifetime, dimensions, terminals, certifications, source) + `T<n>_datasheet_summary.docx`; values with units/source; missing `[not stated]`.
- **cross-reference** — `T<n>_cross_reference.xlsx` + `T<n>_cross_reference_report.docx`; match/mismatch per requirement, electrical differences, certs/lifecycle, closest equivalent + second source, bench tests needed; no invented EOL/data.
- **electrical-test** — `T<n>_electrical_test_summary.xlsx` + `T<n>_electrical_test_report.docx`; per-parameter n, pass/fail, yield %, min/max/mean/sd, outliers, failing rows, formulas/assumptions; local data only.
- **spc** — `T<n>_spc_report.docx` + chart + `T<n>_spc_data.xlsx`; n, subgrouping, charts, Cp/Cpk formulas, normality/assumptions, interpretation against limits.
- **failure-analysis** — `T<n>_failure_analysis_8D.docx`; 8D sections D1–D8, facts vs `[hypothesis]`, tests needed, no invented root cause/results.
- **customer-spec-review** — `T<n>_spec_review.xlsx` + `T<n>_spec_review.docx`; requirement matrix (customer vs ours, meets/gap/not stated/needs test, source), open questions, next steps.
- **tech-research** — `T<n>_tech_research.docx` (optional .xlsx); sourced findings with URL + date, implications for a capacitor manufacturer, risks/open questions, no invented figures.
- **rfq-compare** — `T<n>_rfq_compare.xlsx` + `T<n>_rfq_summary.docx`; supplier/date, unit price/MOQ/lead time/Incoterms/payment/validity, required docs checked, normalised comparison with assumptions, missing docs, no invented prices.
- **deck** — `T<n>_<slug>.pptx` from source files/outline using Machine_Deck style; one idea per slide, figures match sources, sources stated.

## Using a template as the convention for drop-in requests

When a `request.txt` or a dropped file clearly matches one of these templates, Copilot may use the same template id, fields and preferred sites for the auto-created task (filling `fields` from the request/files) — or keep `template: "blank"` and write a complete `request` following the folder's `Example/` instructions. Either way, the folder instructions take priority for formats, and ambiguity is a `BLOCKED` question, not a guess.
