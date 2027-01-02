# Task templates (reference)

`System/task_templates.json` is the **single source**; `System/scripts/sync_templates.ps1` embeds it into `System/index.html` (`taskpilot-templates`). Edit JSON, run `powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\sync_templates.ps1`. New request prefills fields, preferred sites, default folder, type, tools. Blank fields become `[Field label]` → agent asks (`BLOCKED`, exact `missing`). Templates are generic for industry and general use; folder instructions and user fields override defaults. The agent searches **Search first** in order and records date/time for prices/web facts. All type `DOC`.

| Id | Name | Tools | Folder | Outputs (`Done/<folder>/`) & criteria |
|---|---|---|---|---|
| `blank` | Blank (custom request) | (choose) | (choose) | per request |
| `materials` | Supplier / material sourcing | Web search, Excel | Search | `T<n>_material_sourcing.docx` + `.xlsx`: ≥3 suppliers/links, price/MOQ/lead time/certs, top 2, `[unverified]`; no invented prices |
| `flights` | Flight search | Web search, Excel | Search | `T<n>_flight_options.docx` + `.xlsx`: dated options, prices, baggage/refund notes; no invented fares |
| `patents` | Patent search | Web search, Word | Search | `T<n>_patent_search.docx`: query, databases searched, relevant families/claims, dates/links, status notes, gaps |
| `standards` | Standards & compliance check | Web search, Word | Search | `T<n>_standards_check.docx`: standards/clauses, applicability, gaps, actions; official sources only where possible |
| `equipment` | Equipment / product comparison | Web search, Excel | Search | `T<n>_equipment_comparison.docx` + `.xlsx`: criteria table, sources, trade-offs, recommendation |
| `data-stats` | Data analysis & statistics | FreePlots, Excel | Excel | `T<n>_<slug>.docx` + `.xlsx`/`.png`: columns, n, method, numbers, chart, assumptions, reproducible steps; local no upload |
| `procedure` | Procedure / maintenance instructions | Word | Procedure | `T<n>_procedure.docx`: purpose, scope, tools, safety, numbered steps, checks, records; gaps/assumptions explicit |
| `datasheet-extract` | Datasheet / specification extraction | Excel, Web search | Search | `T<n>_datasheet_extract.xlsx` (one row/product or part: requested or standard technical/commercial specs + source) + `T<n>_datasheet_summary.docx`; missing `[not stated]` |
| `cross-reference` | Product / part cross-reference | Web search, Excel | Search | `T<n>_cross_reference.xlsx` + `T<n>_cross_reference_report.docx`: candidates, requirement-by-requirement match, differences, lifecycle/certs, nearest equivalent + second source |
| `electrical-test` | Test / QC summary | Excel, FreePlots | Excel | `T<n>_test_qc_summary.xlsx` + `T<n>_test_qc_report.docx`: n/min/max/mean/sd/yield/outliers, failing rows, formulas/limits/assumptions; local no upload |
| `spc` | Process capability / SPC | Excel, FreePlots | Excel | `T<n>_spc_report.docx` + `T<n>_spc_data.xlsx` + chart: n, subgrouping, normality, Cp/Cpk or I-MR, limits, assumptions |
| `failure-analysis` | Failure analysis / 8D | Excel, Word | Quality | `T<n>_failure_analysis.docx` + `.xlsx`: evidence, containment, root cause, 5-why, corrective/preventive actions, verification |
| `customer-spec-review` | Customer specification review | Word, Excel | Sales | `T<n>_customer_spec_review.docx` + `.xlsx`: requirement-by-requirement compliance matrix, gaps/questions, risks, assumptions |
| `tech-research` | Technology / market research | Web search, Word | Search | `T<n>_tech_research.docx` (optional `.xlsx` comparison): cited findings with dates, comparison, implications, risks, open questions |
| `rfq-compare` | RFQ / supplier quote comparison | Excel, Word | Purchasing | `T<n>_rfq_compare.xlsx` + `T<n>_rfq_summary.docx`: normalised total, lead time, terms, compliance, cheapest compliant option, risks |
| `deck` | Presentation deck from data | PowerPoint, Excel | PowerPoint | `T<n>_<slug>.pptx` from sources/outline, clean corporate style (`System/templates/Machine_Deck.pptx`); one idea/slide, figures match sources |

Fields and Search-first sites live in `System/task_templates.json` (prefills fields/sites). User-added search links are remembered per template in board `settings.siteHistory` and shown as clickable proposals on the next New request; existing task links are also proposed.

Dropped `request.txt`/files matching a template may use that id/fields/sites or `template: "blank"` with complete `request` per folder `Example/`. Folder instructions take priority; ambiguity = `BLOCKED` question.
