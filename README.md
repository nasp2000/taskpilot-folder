# TaskPilot

Portable, no-admin task folder for **Microsoft 365 Copilot**, **OpenCode**, and other MCP-capable agents. Drop inputs into `Work/<folder>/`, manage the queue in `System/index.html`, and let local automation produce results in `Done/<folder>/`. Runs on **Windows** and **Linux / Raspberry Pi**.

- Repo: <https://github.com/nasp2000/taskpilot-folder>
- Docs: [`System/README.md`](System/README.md) · [`System/SETUP.md`](System/SETUP.md) · [`System/AGENT.md`](System/AGENT.md) · [`System/MCP.md`](System/MCP.md)

## Key points

- **Board and workflow:** `System/index.html` holds tasks, schedule and settings. Inputs stay in `Work/`; deliverables go to mirrored `Done/` paths. `System/state/work-ledger.json` tracks processed files. Drop-ins (files, a `.txt` request, or `request.txt` alone) wait 15 min before starting; the watcher then creates the task and links the ledger without an LLM, and the runner writes final outputs to the ledger and `execution.md`. Original files stay in `Work/` (only the user deletes them); processed inputs get a `.taskpilot-done` sidecar marker. An `Example/` folder is always learned first into the folder skill (`System/instructions/<folder>/`).
- **Agents:** Windows browser Copilot and CLI agents (OpenCode) run through the same queue. The supervisor wakes every 20 min, starts a detached runner chain, waits up to 180 s for start, then sleeps. When a task closes, the next runnable task starts immediately; default is **one task at a time** (`parallelism = 1`), except one paid + one free task may run together when they use different, non-overlapping folders and no shared tools. CLI runs reuse their session and get checkpoints, retries, logs, handovers and output validation.
- **Models:** two task policies only — **Free daily** (default): OpenCode free → Gemini free → NVIDIA free, then wait/block until reset (never auto-switches to paid); **Paid (Go)** only when explicitly chosen. Model tables are editable in Settings → **Models & fallback**.
- **MCP only:** agents integrate through `System/scripts/TaskPilot-Mcp.ps1 -Mcp` (board, orchestration, supervisor tools). External channels and orchestration (email/chat, webhooks, polling, housekeeping) stay outside TaskPilot. Agent-owned fields are restricted by `System/permissions.json`; active claims are exclusive until stale.
- **Extras:** folder browser for `Work/`/`Done/` with file download and **Download ZIP**; History with backups, snapshots and agent metrics; optional docgen (Office/text templates with verification); first-use portable tools installed into `System/Software/` (SHA-256 verified); self-update with backups.

## Quick start

1. Copy the repo, or update a live folder with `System/scripts/Sync-TaskPilot.ps1 -SourceDir <repo> -TargetDir <runtime>` (preserves tasks, settings, `Work/`, `Done/`, state, logs, Archive and Software).
2. Launch with `TaskPilot-Windows.vbs` (Windows) or `bash TaskPilot-Linux.sh` (Linux/RPi, `pwsh` 7). Optional LAN web page on port 8098 via `Install-TaskPilotScheduler.ps1 -Web` or Settings. Opening `System/index.html` directly is read-only.
3. First LAN web use: user and password start empty. Open Settings from the **Web login is not set** notice, set user + password + confirmation, and save. Only a SHA-256 hash is stored; HTTP Basic auth is required afterwards.
4. In Settings, confirm schedule, interval (default **20 min**, min 15), parallel slots, agents, models and updates. Create tasks with **New request** or drop files into `Work/<folder>/`.
5. Connect MCP agents: `pwsh -NoProfile -File System/scripts/TaskPilot-Mcp.ps1 -Root . -Config` (or `-ConfigFormat opencode|vscode`), or use CLI commands (`list|get|add|claim|update|complete|block|approve|reject`).

## Requirements and safety

- **Requirements:** Windows PowerShell 5.1 + .NET; Edge/Chrome for browser Copilot; Office only for COM rendering (optional). Linux/RPi: PowerShell 7 (`pwsh`), cron; optional LibreOffice/poppler. No admin installs, cloud DB or server.
- **Board safety:** writes use a local mutex, snapshot `System/Archive/index-snapshots/`, atomic write with verification/rollback, and integrity checks; snapshots allow recovery after corruption. Automatic task archives live in `System/Archive/T<n>.json`. OneDrive/SharePoint is not a distributed lock: keep one writer machine.
- **Network:** local bridge binds `127.0.0.1` and requires the `X-TaskPilot: 1` header. The web server binds `0.0.0.0:8098`; without credentials it starts open for first-use setup, then demands Basic auth. No plaintext passwords are stored; trusted LAN only (no TLS).
- **Secrets and portability:** never put secrets or personal data in tasks, skills, logs or `System/index.html`; use OS environment/credential stores. After moving the folder, rerun the tool helper / scheduler installer to refresh paths.
- **Tests:** native PowerShell suite (no Node/Python/browser): `pwsh -NoProfile -File System/tests/Test-TaskPilot.ps1` on Linux/RPi, or `powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\tests\Test-TaskPilot.ps1` on Windows. See [`System/tests/README.md`](System/tests/README.md).

## License

MIT — see [`LICENSE`](LICENSE). Contributions: [`CONTRIBUTING.md`](CONTRIBUTING.md). No company/client data, credentials or personal paths.
