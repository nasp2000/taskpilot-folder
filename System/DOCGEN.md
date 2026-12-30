# Deterministic document generator (Office + text templates)

`System/scripts/docgen.ps1` turns `Example/` template into output (`--flag value`/`-Flag value`). **No deps:** Windows PowerShell 5.1 + .NET (`System.IO.Compression`, C# `Add-Type`) + Office COM; no Python/Node/Office bundle/admin. Linux/RPi: `docgen.sh` + `pwsh`.
- `System/scripts/docgen.ps1` CLI `learn|generate|verify|run`; `System/scripts/docgen_core.cs` C# 5 ZIP/PNG/diff helper; `System/scripts/Render-Office.ps1` COM (`.pptx` → `Slide1.PNG…`; `.docx`/`.xlsx` → `rendered.pdf`); `System/instructions/<folder>/docgen-spec.json` spec (with `instructions.md`+`learning.json`).
- `System/scripts/docgen.cmd`: `%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe -NoProfile -ExecutionPolicy Bypass -File docgen.ps1 %*`; `System/scripts/docgen.sh`: `pwsh -NoProfile -File docgen.ps1 "$@"` (PATH `pwsh`, `TASKPILOT_PWSH`, `System/Software/pwsh/pwsh`).

**No renderer** (Office/COM fail) → verify `error` (exit 2), never `pass`; COM hidden (`Visible=$false`/`WithWindow=0`), locked desktop → `error`, nothing delivered.

## Flow
1. **Example** `Work/<folder>/Example/` read-only; one Office file auto; several → `--example <filename>`; text only if no Office template.
2. **Learn** `System\scripts\docgen.cmd learn --example-dir Work\<folder>\Example --spec-out System\instructions\<folder>\docgen-spec.json` (Linux/RPi `System/scripts/docgen.sh learn --example-dir Work/<folder>/Example --spec-out System/instructions/<folder>/docgen-spec.json`). Spec: template path, `sha256`, `tokens`, `slots` (`replace`, `photo`, bbox/EMU), token boxes, `learnedAt`, `exampleSha256`; review slots (`"replace": false` logos/decorative or `"photo"`) and note in `instructions.md`.
3. **`data.json`** `{{token}}` → string/number/boolean (`null`/list/object rejected), e.g. `{ "title": "Quarterly review", "photos": ["cover.jpg"] }`. `photos` optional rel. Work folder; else all Work images recursive natural sort, count = replaceable slots; not copied to `Done/`. `.png/.jpg/.jpeg/.gif/.bmp` center-cropped.
4. **Run** `System\scripts\docgen.cmd run --spec System\instructions\<folder>\docgen-spec.json --work-dir Work\<folder> --out Done\<folder>\<name>.<ext>` (Linux/RPi `System/scripts/docgen.sh run --spec System/instructions/<folder>/docgen-spec.json --work-dir Work/<folder> --out Done/<folder>/<name>.<ext>`). First `System/Temp/verify/<name>/generated.<ext>` + `report.json` (+ page/diff PNGs); copied to `--out` only on `pass` (exit 0). Exit `1` = fail verification (structure/placeholders/visual); exit `2` = error (missing `data.json` key, photo mismatch, stale spec, no renderer, unsupported template…). Failure stays in `System/Temp/verify/<name>/`, not delivered → `BLOCKED`/retry; never hand-edit after pass.
5. **Example changes** watcher **LEARN FIRST**; rerun `learn` (review `replace`/`photo`); `generate`/`verify`/`run` refuse stale `exampleSha256` (`spec is stale`).
Other flags: `generate --output` (unverified); `verify --example ... --output ... [--spec ...] --report-dir ...`; `--root <dir>`.

## Formats
- `.pptx`: tokens in slides; all pictures slide order; center-crop.
- `.docx`: tokens body/headers/footers/tables; inline/anchor body pictures replaced (own image part+relationship; original media kept); header/footer not.
- `.xlsx`: tokens `xl/sharedStrings.xml` (`si` rich-text), inline (`is`), cached string cells (`v`), header/footer (`oddHeader`/`oddFooter`/…); no picture replacement.
- `.txt`/`.md`/`.csv`/`.rtf`: plain `{{token}}`, preserving UTF-8/UTF-16 BOM/Latin-1 (`.rtf` Latin-1). ZIPs: sorted entries, fixed 1980 timestamps → byte-identical on same inputs.

## Verify (`report.json`)
`status` `pass`/`fail`/`error`; `error` = reason (printed).
1. **Structural** (`structural.ok`, `differences`): same ZIP parts (only added image media), no unresolved placeholders, cloned layout: pptx slide size/count + shape tags/names/geometry/text; docx paragraphs/tables/pictures/headers/footers; xlsx sheets/dimensions/cells/merges; text (tokens wildcards).
2. **Render** (`renderer`): both via `Render-Office.ps1`; PowerPoint COM → slide PNGs; Word/Excel COM → PDF page counts equal.
3. **Visual** masked pixel diff `maxChangedFraction=0.01`, `pixelThreshold=24`, `maskPaddingPx=2` (overridable); masks for replaced pictures/tokens; `.docx`/`.xlsx` no PDF/text tool, no tokens+replaced pictures → full-page diff; text skips rendering (`visual.reason`).

## Notes
`docgen.cmd`: Windows PowerShell 5.1 only; `.NET`/C# compile first run; no downloads/Python/admin. Linux/RPi: LibreOffice headless (`soffice`/`libreoffice`) → PDF → `pdftoppm`; none → `error`, never false `pass`. `Render-Office.ps1` needs Office + unlocked desktop; COM fail → `error`, nothing delivered.
