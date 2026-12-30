# Folder skills (learned from `Example/`)

Each `Work/<folder>/` can have its own `Example/` subfolder for a different objective. Copilot turns each folder's examples into that folder's **own independent folder skill** here, mirroring the Work folder path:

```
Work/SWs/Example/            ->  System/instructions/SWs/instructions.md  +  learning.json
Work/SWs/Reports/Example/    ->  System/instructions/SWs/Reports/instructions.md  +  learning.json
Work/Excel/Example/          ->  System/instructions/Excel/instructions.md  +  learning.json
```

Each folder has its own learning. Never mix learning between folders. Empty `Example/` placeholders with no prior learning need no files and are ignored by the detector.

## Learn first, then work

When examples are added or changed, Copilot must **view the examples, create/update the folder skill and `learning.json`, and only then do any work in that folder**:

1. **Detect:** the local watcher compares `Work/<folder>/Example/` file content fingerprints (`sha256`) with `System/instructions/<folder>/learning.json`; it lists the folder under **LEARN FIRST** with the changed file(s) (new `+`, changed `~`, removed `-`) and also flags missing/unreadable skill files. Power Automate flows send the agent to rebuild when an example changes.
2. **View examples:** read every file in `Example/` (including images and notes), using the changed file(s) named as the primary evidence. The old `instructions.md` is only context; the example files outrank it.
3. **Rewrite the skill (latest learning wins):** replace `instructions.md` with the current understanding. Remove or fix rules contradicted by the new examples; never keep contradictory old guidance. Latest learning is the source of truth for that folder.
4. **Update `learning.json`:** write the complete map of the current `Example/` files with `sha256`, `size` and `modified` (UTC), `learnedAt`, `folder`, `schema` and `skill`. The detector then considers the folder learned until an example changes again.
5. **Deterministic template spec (when a supported template is in `Example/`):** for `.pptx`, `.docx`, `.xlsx`, `.txt`, `.md`, `.csv` or `.rtf` run `System\scripts\docgen.cmd learn --example-dir Work\<folder>\Example --spec-out System\instructions\<folder>\docgen-spec.json (Windows) or System/scripts/docgen.sh learn --example-dir Work/<folder>/Example --spec-out System/instructions/<folder>/docgen-spec.json (Linux/Raspberry Pi)`, review picture slots (`"replace": false` for logos/decorative images, or set `"photo"`), and mention the spec path, tokens and slot rules in `instructions.md`. This spec lets Copilot clone the template and fill only `{{tokens}}`/photos deterministically; see `System/DOCGEN.md`. Delete/ignore a stale `docgen-spec.json` only by relearning (never keep one that matches an old example).
6. **Log:** a `Runs` row with Action `Instructions`, an `Instructions` row in `System/database/TaskPilot_Database.xlsx` (Date, Folder, Instructions File, Examples Used, Summary), and an execution log line `- YYYY-MM-DD HH:MM | folder <folder> | learned from Example | System/instructions/<folder>/instructions.md`.
7. **Work only after that:** apply the folder skill to tasks/files in `Work/<folder>/`. If an example changes again while working, relearn before producing output. Ambiguous/unreadable examples -> `BLOCKED` with the exact question; do not use stale rules or guess.

## What `instructions.md` contains

1. **Purpose** — what this folder's work is for (from the examples).
2. **Inputs** — file types, sheets/columns, expected structure and assumptions.
3. **Expected output** — file names and formats, what goes in `Done/<folder>/`.
4. **Steps / rules** — how to transform an input into the expected output, based on the examples.
5. **Formatting and naming** — sheets, templates, headers, numbering, naming pattern.
6. **Checks** — what to verify before `DONE`.
7. **Edge cases / open questions** — anything the examples do not settle.
8. **Template spec (if `docgen-spec.json` exists)** — template name, the `{{token}}` keys and what each means, which picture slots are replaced (`replace`: true) vs decorative (`false`), and whether a slot has a fixed `"photo"` filename.

Keep it concise, actionable and in English. If the examples are ambiguous, write what you understood and ask the exact question on the task (`state: BLOCKED`, `missing`) rather than guessing.

## `learning.json` format

```json
{
  "schema": "taskpilot.folder-learning.v1",
  "folder": "Excel",
  "examples": {
    "input.csv": { "sha256": "9f2c...e1", "size": 1234, "modified": "2026-12-28T07:00:00Z" },
    "notes.md": { "sha256": "a1b2...c3", "size": 456, "modified": "2026-12-28T07:00:00Z" }
  },
  "learnedAt": "2026-12-28 07:10",
  "skill": "System/instructions/Excel/instructions.md"
}
```

- `examples` keys are paths relative to `Example/` (forward slashes), including subfolders. Ignore temp files (`~$*`, `*.tmp`, dotfiles) in examples.
- `sha256` is the file content hash; `size` bytes; `modified` UTC (`yyyy-MM-ddTHH:mm:ssZ`).
- Rewrite the whole object on every relearn (latest wins); do not leave removed example keys.
- If all examples are removed, relearn: update `instructions.md` to say there are no examples and set `examples: {}`.

## Rules

- `Example/` is read-only reference material; it is never processed as work and never copied to `Done/`.
- `instructions.md` and `learning.json` are maintained by Copilot (the user may add a rule; mention it). Never delete them — update them.
- Per-folder learning applies only to that folder and its subfolders (unless a subfolder has its own `Example/` + skill).
- Changed example = changed content (`sha256`), even if the timestamp looks old; the changed file triggers relearning and the latest learning replaces the old rules.
- Global rules live in `System/AGENT.md`; cross-folder reusable know-how lives in `System/Skills/` (not folder-specific learning). Do not duplicate them here.
