# Folder skills (learned from `Example/`)

Each folder's examples → its **own independent folder skill** here, mirroring Work path (`Work/<folder>/Example/`):
```
Work/SWs/Example/            ->  System/instructions/SWs/instructions.md  +  learning.json
Work/SWs/Reports/Example/    ->  System/instructions/SWs/Reports/instructions.md  +  learning.json
Work/Excel/Example/          ->  System/instructions/Excel/instructions.md  +  learning.json
```
Never mix learning between folders. Empty `Example/` with no prior learning needs no files.

## Learn first, then work
On example change, Copilot must **view examples, create/update skill + `learning.json`, then work**:
1. **Detect:** watcher compares `Work/<folder>/Example/` `sha256` with `System/instructions/<folder>/learning.json`; lists **LEARN FIRST** (new `+`, changed `~`, removed `-`), flags missing/unreadable skill files; the watcher/agent rebuilds the skill on change.
2. **View examples:** read every file in `Example/`; changed files primary; old `instructions.md` context only.
3. **Rewrite skill (latest wins):** replace `instructions.md`; remove/fix contradicted rules.
4. **Update `learning.json`:** complete map of current `Example/` files with `sha256`, `size`, `modified` (UTC), `learnedAt`, `folder`, `schema`, `skill`.
5. **Template spec** (`.pptx`, `.docx`, `.xlsx`, `.txt`, `.md`, `.csv`, `.rtf`): `System\scripts\docgen.cmd learn --example-dir Work\<folder>\Example --spec-out System\instructions\<folder>\docgen-spec.json` (Linux/RPi `System/scripts/docgen.sh learn --example-dir Work/<folder>/Example --spec-out System/instructions/<folder>/docgen-spec.json`); review slots (`"replace": false` logos/decorative or `"photo"`), note spec path/tokens/slot rules in `instructions.md` (`System/DOCGEN.md`). Stale → relearn only.
6. **Log:** `Runs` Action `Instructions`; `Instructions` row `System/database/TaskPilot_Database.xlsx` (Date, Folder, Instructions File, Examples Used, Summary); log `- YYYY-MM-DD HH:MM | folder <folder> | learned from Example | System/instructions/<folder>/instructions.md`.
7. **Work only after that:** apply folder skill to `Work/<folder>/`; example changes again → relearn first. Ambiguous/unreadable → `BLOCKED` with exact question; never stale/guess.

## `instructions.md` contents
1. **Purpose**; 2. **Inputs** (types, sheets/columns, structure, assumptions); 3. **Expected output** (names/formats, `Done/<folder>/`); 4. **Steps/rules**; 5. **Formatting/naming**; 6. **Checks** before `DONE`; 7. **Edge cases/open questions**; 8. **Template spec** if `docgen-spec.json` (template name, `{{token}}` keys/meaning, `replace: true` vs decorative `false` slots, fixed `"photo"` filename). Ambiguity → ask exact question (`state: BLOCKED`, `missing`).

## `learning.json`
```json
{ "schema": "taskpilot.folder-learning.v1", "folder": "Excel",
  "examples": { "input.csv": { "sha256": "9f2c...e1", "size": 1234, "modified": "2026-12-28T07:00:00Z" } },
  "learnedAt": "2026-12-28 07:10", "skill": "System/instructions/Excel/instructions.md" }
```
- `examples` keys rel. `Example/` (slashes, incl. subfolders); ignore temp (`~$*`, `*.tmp`, dotfiles). `sha256` hash; `size` bytes; `modified` UTC (`yyyy-MM-ddTHH:mm:ssZ`).
- Rewrite whole object every relearn (latest wins, no removed keys). All removed → `examples: {}`.
- `Example/` read-only, never processed/copied to `Done/`. `instructions.md`/`learning.json` maintained by Copilot (user may add rule; mention); never delete, update. Global `System/AGENT.md`; cross-folder `System/Skills/`; don't duplicate.
