# Teams integration — one OneDrive, one owner, invited users via Teams

**Starting model:** `TaskPilot` lives in **one owner's OneDrive** and the owner's Copilot does the work. Other people do **not** need access to that OneDrive, `System/`, `Done/` or `index.html`. They are invited to a **Teams channel** (or group chat) and submit requests and files there; a Power Automate flow running on the owner's connection copies what they send into the owner's `Work/`, and Copilot replies to them in Teams. Each copy in another user's OneDrive is independent (its own Copilot, state, archive, ledger, database).

## How a Teams request flows (owner's OneDrive)

```
Requester (Teams member/guest)
  → posts message + attachments in channel "TaskPilot Requests" (or DMs the TaskPilot agent)
  → Power Automate (owner's connection):
       saves attachments → owner OneDrive TaskPilot/Work/Teams/<Sender>/<R-YYYYMMDD-HHMMSS>/
       writes request.txt (From: Name <email>; Date; message; attachment names)
       optional: replaces/creates the matching request task in index.html
  → detector (Flow A/B or owner's Windows watcher) sees the new Work files
  → Copilot (owner's account, System/AGENT.md):
       creates task T<n>     title: "<Name> — <short title>"     requester: "Name <email>"
       folder: "Teams/<Sender>/<R-...>"   (+ template/fields/sites if the message fits one)
       reads request.txt + attachments (images visible/usable), follows Example/instructions/templates
       writes results to Done/Teams/<Sender>/<R-...>/ (same relative subfolders)
       archive, ledger, database, log; status on index.html
  → Copilot/flow replies in the Teams thread, @mentioning the requester:
       receipt: "T<n> — <title>, queued / running (schedule …)"
       DONE: one-line summary + output file name + link/attachment
       BLOCKED: the exact question from missing, in the thread
```

- **Images and other files** follow the same route; attachments copied into `Work/Teams/...` are normal inputs (images are viewed/used by Copilot; see `System/AGENT.md`).
- **Tasks without files** (just a Teams message) also work: the flow writes `request.txt` only; the task runs like a normal request.
- **Folder routing:** default is `Teams/<Sender>/<R-id>`. If the message starts with `Folder: Excel` (or `Search`, `Travel`, `PowerPoint`, `SWs`) the flow can route to `Work/<Folder>/<Sender>/<R-id>/` using only an allow-list of existing Work folders (never arbitrary paths; sanitize the sender name and reject `..`).
- **Request ID:** `R-YYYYMMDD-HHMMSS` (unique folder per request, no overwrites). Filenames sanitized; reject path separators/traversal; keep last part of the name.

## Setting it up (owner, no admin for the channel itself)

1. **Create the team/channel** (or use an existing team): e.g. team **Operations**, channel **TaskPilot Requests**. Invite the people who may request work as members (or guests per company policy). They do not need OneDrive access.
2. **Teams channel intake flow** (Power Automate, owner's connections):
   - Trigger: **When a new channel message is added** (Teams connector; or "For a selected message" if you want manual forwarding).
   - Filter: ignore the owner's own posts and bot/Flow messages; optional allow-list of sender emails.
   - Create request folder in owner OneDrive: `Work/Teams/<sanitized-sender>/<R-YYYYMMDD-HHMMSS>/`.
   - Save each attachment there (download content with Teams/Graph action → OneDrive **Create file**); limit size/type accordingly; if a file is too large or the attachment is a SharePoint link, save a `links.txt` note instead.
   - Write `request.txt` in the folder: sender name/email, date/time, message text, attachment names, optional `Folder:` line.
   - Optional: show "queued" in the channel (see step 4).
3. **Detection:** the new files trigger Flow A/B or the local Windows watcher automatically (Flow B scans `Work/` vs ledger every `everyMinutes`; watcher does the same locally), after the 15-minute settle wait for files in `Work/` (no task starts before the files have been in `Work/` for 15 minutes). No extra step if one of them is configured.
4. **Reply flow (or agent Teams action):**
   - On receipt: the agent/flow posts `T<n> — <title> · queued` in the message thread; on `DONE` posts the summary + output path/file link; on `BLOCKED` posts the exact `missing` question. Use **one** sender (agent Teams reply or flow with `System/logs/teams-notified.json` dedup) to avoid duplicates.
   - To return a file: link to the owner's OneDrive file with a "specific people" link for the requester (tenant-only), or attach a copy in the Teams thread if company policy allows. Never share the whole folder; never send secrets/personal data not meant for that requester.
   - `settings.notifyTeams` (default on) controls DONE/BLOCKED notifications; for Teams-origin requests reply in the origin thread; for board/drop-in requests notify the `requester` if known, else the owner.
5. **Optional — ask the Copilot agent directly in Teams** (Copilot Studio, `COPILOT_STUDIO.md`): users can DM/@mention the TaskPilot agent to ask for a task; it creates the task with the requester's name in the title and asks for missing fields. For files, point users to the channel flow above (or attach via the agent only if the runtime supports saving attachments).

Notes for the intake flow:
- Sanitize sender names (`[^A-Za-z0-9._-]` → `_`), cap length; create unique R-id regardless of message; avoid overwriting (`Create file` with unique path, retry suffix `-2` if exists).
- Reject empty messages and requests with neither text nor attachments; optional allow-list; rate-limit/ignore repeated identical messages.
- Storage limit: keep copied attachments small/medium; for huge files, ask users to put a SharePoint link in the message and the agent works from the link only if policy allows (otherwise BLOCKED asking for a smaller file or a shared link).
- Never let requesters write to `index.html`, `System/`, `Done/` or the owner's `.git`/secrets; their only input is Teams (message/attachments) → `Work/Teams/...`.

## Owner notifications and audit summaries

- `settings.notifyTeams` (checkbox in Copilot settings, default on): DONE/BLOCKED notifications and the weekly maintenance audit summary go to the requester when known, otherwise the owner/channel. With `false`, no automatic Teams notifications; manual replies are still allowed.
- Duplicate guard: if both the agent and a flow send messages, choose one sender or keep a `System/logs/teams-notified.json` map (`task → last notified state/updatedAt`) and skip already-sent states.
- The weekly audit summary (if enabled, `System/audits/`) goes to the owner/channel with the report link (`System/audits/audit-YYYY-Www.md`), top proposals, follow-up count; requesters do not see internal audit details.

## Later (not needed for the first version)

- **SharePoint team library:** if the team wants one shared copy, move TaskPilot to a SharePoint document library and swap OneDrive for Business actions for SharePoint actions. Then a Microsoft List intake/mirror and channel tabs (see below) make sense; keep `index.html` as the only task state.
- **Microsoft Lists:** **TaskPilot Requests** (intake form: Request, Details, Folder, Priority, Template, Requested by, Status, Task ID, Output) and **TaskPilot Tasks** (one-way mirror of `index.html`: Task ID, Title, State, Priority, Folder, Template, Tools, Requester, Output, Updated, Archive link). CSV templates in `System/automations/` (`Teams_Requests_List_template.csv`, `Teams_Tasks_List_template.csv`). Never write state from a list back to `index.html`.
- **Separate copies per user:** each copy in another user's OneDrive is an independent TaskPilot — see `System/CLONE.md`. Do not point two owners' watchers at the same OneDrive; if two PCs sync the owner's folder, run the watcher on one PC only (or use a leader file).
