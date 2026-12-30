# Deterministic document generator (Office + text templates) — native Windows

`System/scripts/docgen.ps1` turns a folder's `Example/` template into a finished file
**deterministically**: it clones the template's layout and styles and replaces only
the `{{placeholder}}` tokens (from `Work/<folder>/data.json`) and the picture slots
(from the Work images). Copilot writes the content (`data.json`, photos,
`instructions.md`); the script owns the geometry and never invents content.

Supported templates: **`.pptx`, `.docx`, `.xlsx`, `.txt`, `.md`, `.csv`, `.rtf`**.
Works for any `Work/<folder>/` (including nested folders), with or without
`index.html` open.

**No dependencies:** everything is built into Windows — Windows PowerShell 5.1,
the .NET Framework classes that ship with it (`System.IO.Compression`, inline C#
helper compiled by `Add-Type`), and the **installed Microsoft Office apps** through
COM for rendering. No Python, no Node, no LibreOffice/poppler bundle, no admin
rights. The only account/tool needed is Microsoft 365 Copilot (which includes the
Office apps used for rendering). `System/Software/FreePlots.exe` is an optional
pre-existing user tool, not used by the automation or by `docgen`.

## Runtime and files

| File | Role |
|---|---|
| `System/scripts/docgen.ps1` | CLI: `learn`, `generate`, `verify`, `run` (PowerShell 5.1; accepts `--flag value` or `-Flag value`). |
| `System/scripts/docgen_core.cs` | small C# 5 helper compiled on the fly by `Add-Type`: deterministic ZIP read/write, image size headers, PNG decode/encode + masked pixel diff (pure .NET, no GDI/System.Drawing). |
| `System/scripts/docgen.cmd` | Windows launcher: runs `%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe -NoProfile -ExecutionPolicy Bypass -File docgen.ps1 %*`. |
| `System/scripts/docgen.sh` | Linux / Raspberry Pi launcher: runs `pwsh -NoProfile -File docgen.ps1 "$@"` (pwsh in PATH, `TASKPILOT_PWSH`, or portable `System/Software/pwsh/pwsh`). |
| `System/scripts/Render-Office.ps1` | Windows renderer using the installed Office COM apps: `.pptx` → `Slide1.PNG…`; `.docx`/`.xlsx` → `rendered.pdf`. |
| `System/instructions/<folder>/docgen-spec.json` | Learned spec for that folder's template (stored next to `instructions.md` + `learning.json`). |

**If no renderer is available (Microsoft Office missing / COM fails) the verifier
returns `error` (exit 2) for Office files — it never reports `pass` without
rendering.** Office COM is started hidden (`Visible=$false` / PowerPoint opened with
`WithWindow=0`), but it needs an unlocked interactive desktop: on a locked session
the render step returns `error` and nothing is delivered.

## Folder flow

1. **Example** — put the reference file in `Work/<folder>/Example/` (read-only). If the
   folder has exactly one Office file it is chosen automatically; with several
   templates pass `--example <filename>`. Plain text files in `Example/` are only used
   as templates when there is no Office file (so `notes.md` next to a `.pptx` is ignored
   as template but still learned as an example).
2. **Learn first** (same run as `instructions.md`/`learning.json`):
   ```bat
   System\scripts\docgen.cmd learn --example-dir Work\<folder>\Example --spec-out System\instructions\<folder>\docgen-spec.json
   # Linux/Raspberry Pi: System/scripts/docgen.sh learn --example-dir Work/<folder>/Example --spec-out System/instructions/<folder>/docgen-spec.json
   ```
   The spec records the template path, its `sha256`, `tokens`, picture `slots`
   (`replace`, `photo`, `bboxEmu`), `tokenBoxes` (pptx shapes containing tokens) and
   `learnedAt`. **Review it:** set `"replace": false` for logos/decorative pictures
   (so they are neither replaced nor hidden in the visual check) or set `"photo"` on
   every slot to a filename in the Work folder. Default: every picture is a slot,
   filled in natural filename order. Mention the spec and the token list in
   `instructions.md`.
3. **Prepare content in `Work/<folder>/`:**
   - `data.json` — JSON object mapping every token key to a string, number or boolean
     (`null`, lists and objects are rejected). Example:
     ```json
     { "title": "Quarterly review", "client": "ACME", "date": "2026-12-28",
       "photos": ["cover.jpg", "plant.png"] }
     ```
     `photos` is optional: a list of image filenames (relative to the Work folder) in
     slot order. Without it, all images in the Work folder (outside `Example/`,
     recursively, natural sort) are used and their count must equal the replaceable
     slot count. `data.json` is not copied to `Done/`.
   - Images: `.png`, `.jpg`, `.jpeg`, `.gif`, `.bmp`; center-cropped (“cover”) to the
     slot frame so the aspect ratio is preserved.
4. **Run (generate → verify → deliver only on pass):**
   ```bat
   System\scripts\docgen.cmd run --spec System\instructions\<folder>\docgen-spec.json --work-dir Work\<folder> --out Done\<folder>\<name>.<ext>
   # Linux/Raspberry Pi: System/scripts/docgen.sh run --spec System/instructions/<folder>/docgen-spec.json --work-dir Work/<folder> --out Done/<folder>/<name>.<ext>
   ```
   The output goes first to `System/Temp/verify/<name>/generated.<ext>`, renders and a
   report `System/Temp/verify/<name>/report.json` (plus page PNGs and diff PNGs) are
   written, and the file is copied to `--out` **only when the report status is `pass`**
   (exit code 0). Exit `1` = verification failed (structure/placeholders/visual);
   exit `2` = error (missing `data.json` key, photo count mismatch, stale spec, no
   renderer, unsupported template…). On failure the generated file stays in
   `System/Temp/verify/<name>/` for diagnosis and is **not** delivered — mark the task
   `BLOCKED`/retry with the report reason. Never hand-edit a deliverable after it passes.
5. **Example changes:** the watcher lists the folder under **LEARN FIRST**; rerun
   `learn` (and review `replace`/`photo` again). `generate`/`verify`/`run` refuse a
   spec whose `exampleSha256` no longer matches the template (`spec is stale`).

Standalone actions: `generate` writes to `--output` without verification (use for
debugging only); `verify --example ... --output ... [--spec ...] --report-dir ...`
can check any output. `--root <dir>` overrides the TaskPilot root used for relative
`spec.example` / `exampleFolder` paths (default: two levels above the script).

## Placeholder and picture rules

- Tokens use `{{key}}`; keys are letters/digits/`_`/`.`/`-`/space. A token split
  across Office text runs is merged and replaced (first run keeps the result);
  untouched runs keep their formatting. XML values are escaped; missing keys abort
  before anything is written. Malformed `{{…` or leftover placeholders are errors.
- `.pptx`: tokens in slides; **all pictures** in slide order; center-crop per frame.
- `.docx`: tokens in `word/document.xml`, headers, footers, footnotes, endnotes;
  **inline/anchor pictures in the body** are replaced (each occurrence gets its own
  new image part + relationship; original media is kept untouched). Header/footer
  pictures are not replaced.
- `.xlsx`: tokens in `xl/sharedStrings.xml` (`si` rich-text runs), worksheet inline
  strings (`is`), cached string cells (`v`), and header/footer fields
  (`oddHeader`/`oddFooter`/…). Excel picture replacement is not supported (spec slots
  are empty); put logos in the template instead.
- `.txt`/`.md`/`.csv`/`.rtf`: plain `{{token}}` replacement, preserving UTF-8 BOM,
  UTF-16 BOM or Latin-1 encoding (`.rtf` bytes are Latin-1; avoid non-Latin-1 values).
- Output ZIPs are written with sorted entries and fixed 1980 timestamps: the same
  template + data + photos give byte-identical output.

## Verification (`report.json`)

`status` is `pass`, `fail` or `error`; `error` holds the reason (also printed).
1. **Structural** (`structural.ok` + `differences`): same ZIP parts (only added
   image media are allowed), no unresolved placeholders in the output, and the
   template layout cloned: pptx slide size/count, shape tags/names/geometry and text
   (example tokens treated as wildcards); docx paragraph count/text, tables, picture
   count, headers/footers; xlsx sheet names, worksheet dimensions, cell/merge counts;
   text files match the template with tokens as wildcards.
2. **Render** (`renderer`): example and output are both rendered with the installed
   Office apps (`Render-Office.ps1`). PowerPoint COM exports slide PNGs (`.pptx`);
   Word/Excel COM export PDF (`.docx`/`.xlsx`) and the PDF page counts are compared.
   Page counts must match.
3. **Visual** (`visual`, `pages`): `.pptx` PNG pages are compared pixel by pixel on
   the static regions (default thresholds: `maxMeanDiff=0.01`,
   `maxChangedFraction=0.01`, `pixelThreshold=24`, `maskPaddingPx=2`; override on the
   CLI). Masked (ignored) regions: replaced picture slots and token-bearing shapes
   (spec `slots` + `tokenBoxes`, or derived automatically from the example when no
   spec is passed). Per page: `meanDiff`, `changedFraction`, `comparedPixels`,
   `maskedPixels`, `ok`, and `slide-NN-diff.png` (red = changed, dim = unchanged,
   blue = masked) plus `slide-NN-example.png` / `slide-NN-output.png`.
   For `.docx`/`.xlsx`, no extra PDF/text tool is installed: the generator checks
   structure + rendered page count and explicitly records under `visual.reason` why
   the pixel diff was skipped (`replaced picture regions cannot be masked…` or
   `placeholder text regions cannot be masked natively…`). If a `.docx`/`.xlsx`
   template has no tokens and no replaced pictures, full-page pixel diff runs.
   Text templates skip rendering (`visual.reason` says so).

## Windows notes

- `docgen.cmd` only needs built-in Windows PowerShell 5.1; `.NET` and the C# helper
  compile on first run (takes a couple of seconds). No downloads, no Python, no admin.
- On **Linux / Raspberry Pi** use `System/scripts/docgen.sh` with PowerShell 7 (`pwsh`). There is no Office COM there: rendering uses LibreOffice headless (`soffice`/`libreoffice`) → PDF → `pdftoppm`; install those packages if you need render verification (without a renderer `verify` returns `error`, never false `pass`). Structure/placeholders/generation work without them.
- `Render-Office.ps1` drives PowerPoint/Word/Excel with COM and hidden windows; the
  desktop must have Microsoft Office installed and be unlocked during the render
  step. If COM fails → `error`, nothing delivered (task waits/retries).
- Paths with spaces must be quoted (`--work-dir "Work\My Folder"`, etc.).
