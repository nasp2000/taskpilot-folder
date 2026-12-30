# Task templates (reference)

`System/task_templates.json` is the **single source**; `System/scripts/sync_templates.ps1` embeds it into `System/index.html` (`taskpilot-templates`). Edit JSON, run `powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\sync_templates.ps1`. New request prefills fields, preferred sites, default folder, type, tools. Blank fields become `[Field label]` → Copilot asks (`BLOCKED`, exact `missing`). Copilot searches **Search first** in order; records date/time for prices/web facts. All type `DOC`.

| Id | Name | Tools | Folder | Outputs (`Done/<folder>/`) & criteria |
|---|---|---|---|---|
| `blank` | Blank (custom request) | (choose) | (choose) | per request |
| `materials` | Material sourcing | Web search, Excel | Search | `T<n>_material_sourcing.docx` + `.xlsx`: ≥3 suppliers/links, price/MOQ/lead time/certs, top 2, `[unverified]`; no invented prices |
| `flights` | Flight search | Web search | Travel | `T<n>_flights.docx`: ≥3 real options (airline, flights, dates/times, duration, stops, fare, baggage, price, source, date seen); best + cheaper flexible alternative |
| `patents` | Patent search | Web search | Search | `T<n>_patent_search.docx` (optional `.xlsx`): number, title, applicant/inventor, date, legal status, link, relevance; prior art, FTO flags, "not legal advice" |
| `standards` | Standards / compliance | Web search, Word | Search | `T<n>_compliance_check.docx`: current versions, official source, why apply, docs/tests, gaps, notified-body questions; "not legal advice" |
| `equipment` | Equipment / datasheet comparison | Web search, Excel | Search | `T<n>_equipment_comparison.docx` + `.xlsx`: ≥2 models vs requirements + sources, recommendation/trade-offs, missing data flagged |
| `data-stats` | Data analysis & statistics (FreePlots) | FreePlots, Excel | Excel | `T<n>_<slug>.docx` + `.xlsx`/`.png`: columns, n, method, numbers, chart, assumptions, reproducible steps; local no upload |
| `procedure` | Procedure / maintenance instructions | Word | (choose) | `T<n>_<name>_procedure.docx` from `System/templates/Procedure.docx`; one action/step, safety/final checks, no placeholders, sources |
| `datasheet-extract` | Datasheet / spec extraction | Excel, Web search | Search | `T<n>_datasheet_extract.xlsx` (row/part: dielectric, C, Ur, tolerance, ESR/DF, ESL, ripple, temp range, lifetime, dimensions, terminals, certs, source) + `T<n>_datasheet_summary.docx`; missing `[not stated]` |
| `cross-reference` | Component cross-reference | Web search, Excel | Search | `T<n>_cross_reference.xlsx` + `_report.docx`: match/mismatch per requirement, differences, certs/lifecycle, closest + second source, bench tests |
| `electrical-test` | Electrical test / QC summary | Excel, FreePlots | Excel | `T<n>_electrical_test_summary.xlsx` + `_report.docx`: per-parameter n, pass/fail, yield %, min/max/mean/sd, outliers, failing rows, formulas/assumptions; local only |
| `spc` | Process capability / SPC | FreePlots, Excel | Excel | `T<n>_spc_report.docx` + chart + `T<n>_spc_data.xlsx`: n, subgrouping, charts, Cp/Cpk, normality/assumptions, limits interpretation |
| `failure-analysis` | Failure analysis / 8D | Word, Excel | Search | `T<n>_failure_analysis_8D.docx`: D1–D8, facts vs `[hypothesis]`, tests needed, no invented root cause/results |
| `customer-spec-review` | Customer specification review (approval before DONE) | Excel, Word | Search | `T<n>_spec_review.xlsx` + `.docx`: requirement matrix (customer vs ours, meets/gap/not stated/needs test, source), open questions, next steps |
| `tech-research` | Capacitor technology / market research | Web search, Word | Search | `T<n>_tech_research.docx` (+ optional `.xlsx`): sourced findings URL + date, implications, risks/open questions; no invented figures |
| `rfq-compare` | RFQ / supplier quote comparison | Excel, Web search | Search | `T<n>_rfq_compare.xlsx` + `_summary.docx`: supplier/date, unit price/MOQ/lead time/Incoterms/payment/validity, docs checked, normalised comparison, missing docs; no invented prices |
| `deck` | Presentation deck from data | PowerPoint, Excel | PowerPoint | `T<n>_<slug>.pptx` from sources/outline, `System/templates/Machine_Deck.pptx` style; one idea/slide, figures match sources |

Fields and Search-first sites live in `System/task_templates.json` (prefills fields/sites).

Dropped `request.txt`/files matching a template may use that id/fields/sites or `template: "blank"` with complete `request` per folder `Example/`. Folder instructions take priority; ambiguity = `BLOCKED` question.
