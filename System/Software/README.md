# TaskPilot portable tools (free / open-source, no admin)

This folder is for **optional portable tools** the agent may use when a task declares them. The core TaskPilot automation does not require any of them.

**Nothing is bundled in the repository.** At rest this folder contains only this README. Tools, manifests (`<tool>.json`) and `mcp.json` are created **only on first use**, when the LLM/agent needs a tool for a task (or when you explicitly run the helper). Do not commit downloaded binaries; `.gitignore` excludes everything here except this README.

## Automatic download (for the LLM / agent)

When a task requires **FreePlots** or **SolidCraft** and the tool is missing here, **do not ask the user and do not download random binaries**: run the helper script from the project root. It detects the OS/architecture, reads the latest official GitHub release, downloads the matching asset, verifies its SHA-256 against the release checksum file and installs it in `System/Software/`:

| OS / arch | Command |
|---|---|
| Windows | `System\scripts\Get-TaskPilotTools.cmd -Tool FreePlots` (or `-Tool SolidCraft` / `-Tool Blender`) |
| Linux / Raspberry Pi | `System/scripts/Get-TaskPilotTools.sh -Tool FreePlots` (or `-Tool SolidCraft` / `-Tool Blender`) |
| Preview only (no download) | add `-DryRun` |
| Force update | add `-Force` |
| Inspect latest release assets | add `-List` |

**Already installed = no download:** before touching the network the helper checks if the application is already installed on the system (`PATH` / standard locations such as `/usr/bin`, `/usr/local/bin`, `~/.local/bin`, `~/.local/solidcraft/bin`, Windows `Program Files`/`LocalAppData`) or already present in `System/Software/` (with its manifest). In that case it prints `already installed ... (nothing downloaded)` and exits without downloading anything. `-Force` only updates an existing local copy inside `System/Software/`; it does not duplicate a system-installed application.

It also writes `System/Software/mcp.json` with ready-to-use MCP server entries for the available tools (absolute paths on this host; regenerate after moving the folder).

The helper writes `System/Software/freeplots.json` / `System/Software/solidcraft.json` with the installed version, asset name, SHA-256 and executable path (relative to the TaskPilot root). Read the manifest to find the exact executable on that host. Use `-Force` only when the task needs a newer version or the existing build is wrong for the OS/arch.

Manual equivalent for an agent without PowerShell: use the GitHub API `https://api.github.com/repos/<owner>/<repo>/releases/latest`, pick the asset matching the host table below, download it to `System/Temp/`, verify the SHA-256 from `SHA256SUMS`/`SHA256SUMS.txt`, extract and place it in `System/Software/`. Never skip the checksum check.

## Tool catalogue

### FreePlots — https://github.com/nasp2000/FreePlots (MIT)

- Latest release API: `https://api.github.com/repos/nasp2000/FreePlots/releases/latest`
- Windows x64: `FreePlots-windows-x86_64.zip` (contains `FreePlots.exe`) → `System/Software/FreePlots.exe`
- Raspberry Pi aarch64: `FreePlots-rpi4-aarch64.zip` (contains `FreePlots`) → `System/Software/FreePlots`
- Checksums: `SHA256SUMS` in the same release.
- No Linux x86_64 asset in v0.1.6; the helper reports the mismatch instead of installing a wrong binary.
- Use (agent): `System/Software/FreePlots.exe --mcp ...` on Windows or `System/Software/FreePlots --mcp ...` on Linux/RPi; guide in `System/Skills/freeplots-mcp.md`.

### SolidCraft — https://github.com/tangency-labs/solidcraft

- Latest release API: `https://api.github.com/repos/tangency-labs/solidcraft/releases/latest`
- The helper installs the headless **CLI** package into `System/Software/solidcraft/` and records the executable path in `System/Software/solidcraft.json`:
  - Windows x64: `solidcraft-cli-<version>-windows-x64.zip` (fallback `solidcraft-<version>-windows-x64-portable.zip` if CLI asset absent)
  - Windows arm64: `solidcraft-cli-<version>-windows-arm64.zip`
  - Linux x86_64: `solidcraft-cli-<version>-linux-x86_64.tar.gz`
  - Linux/RPi aarch64: `solidcraft-cli-<version>-linux-aarch64.tar.gz`
- Checksums: `SHA256SUMS.txt` in the same release.
- For a desktop GUI, prefer the portable `solidcraft-<version>-windows-x64-portable.zip` extracted under `System/Software/`; the helper itself installs only the portable CLI archive and never installs packages or asks for admin.

### Blender — image/video rendering (free, GPL)

- Official portable builds: `https://download.blender.org/release/` (`Blender<major>.<minor>/`), not GitHub.
- Windows x64: `blender-<ver>-windows-x64.zip` (portable zip, no installer) → extracted under `System/Software/blender/`; checksum `blender-<ver>.sha256`.
- Linux x64: `blender-<ver>-linux-x64.tar.xz`; Raspberry Pi/Linux arm64 has no official Linux-ARM portable build — the system-installed Blender (`/usr/bin/blender`, present on this Pi) is detected and used without downloading.
- Manifest: `System/Software/blender.json` (executable path relative to the TaskPilot root). Headless use for images/videos: `blender --background ...`; guide in `System/Skills/blender-render.md`.
- If Blender is already installed on the system, the helper skips it and downloads nothing.

### MCP for the LLM / agent

`System/Software/mcp.json` is generated by the helper (and refreshed whenever you run it) and contains `{ "mcp": { ... } }` entries using absolute paths on this host:

| Entry | Command | Notes |
|---|---|---|
| `taskpilot` | `<powershell.exe or pwsh> -NoProfile [-ExecutionPolicy Bypass] -File <root>/System/scripts/TaskPilot-Mcp.ps1 -Root <root> -Mcp` | TaskPilot board stdio MCP server (always generated): `taskpilot_list/get/add/claim/update/complete/block/approve/reject`. Same script is a CLI (`-Command list|get|add|...` with `-Id`/`-Json`). It updates `index.html` with snapshot + write lock and doesn't need any downloaded tool. |
| `freeplots` | `<FreePlots> --mcp` | stdio MCP (or `--mcp-http 127.0.0.1:8767 --token ...` if preferred); guide in `System/Skills/freeplots-mcp.md`. |
| `solidcraft` | `<solidcraft-cli> mcp --allow-path <TaskPilot root>` | headless SolidCraft MCP server. |
| `blender` | `<blender-mcp>` | included when a `blender-mcp` server is installed; requires Blender running with the matching add-on/socket. Otherwise use the `blenderCli` path in the same file with `--background` CLI rendering (no MCP needed). |

How to use from the LLM/agent: read `System/Software/mcp.json`, register its `mcp` entries in your MCP client (local/stdio servers) with the provided commands, or call the executable paths directly for CLI work. The `taskpilot` server exposes the board to MCP-capable agents; CLI example: `pwsh -NoProfile -File System/scripts/TaskPilot-Mcp.ps1 -Root . -Command list -Json '{"filter":"waiting"}'`. Never ask an agent to approve/reject on the user's behalf; `REVIEW` tasks wait for the human. Only tools available on this host appear (project-copied or system-installed). Never put credentials in URLs; `mcp.json` has no secrets. Regenerate it after moving the project/USB/share because it stores absolute paths.

## Weekly update

`System/scripts/Update-TaskPilotTools.ps1` keeps the tools already downloaded into `System/Software/` current. It looks only at tools present locally in `System/Software/` (manifest or executable), then calls `Get-TaskPilotTools.ps1 -Force -Tool ...` (latest GitHub release, SHA-256 verified, portable-only). If no tool was downloaded into `System/Software/`, it does nothing and makes no network request. Output is appended to `System/logs/tools-update.log`.

The scheduler installer adds a weekly job automatically (Sunday 04:00 local):
- Windows: hidden Task Scheduler task `TaskPilot-Tools-Update` (`wscript.exe` + `Run-Hidden.vbs` → `Update-TaskPilotTools.ps1`), status `ToolsUpdateInstalled=true`.
- Linux/Raspberry Pi: tagged crontab line `# taskpilot:TaskPilot-Tools-Update` (`0 4 * * 0`), removed by `-Remove`.

TaskPilot itself updates from GitHub separately (daily, `TaskPilot-Update` / `# taskpilot:TaskPilot-Update`); see `System/automations/SELF_UPDATE.md`.

Manual run: `System\scripts\Update-TaskPilotTools.ps1` (Windows PowerShell 5.1) or `pwsh -NoProfile -File System/scripts/Update-TaskPilotTools.ps1` (Linux/RPi); add `-DryRun` to preview.

## Rules

- **Portable only:** downloads are extracted into `System/Software/` — no system installation, no `sudo`/admin, no registry/services. Never download or run installers (`setup.exe`, `.msi`, `.deb`, `.rpm`, `.pkg`, `.pkg.tar.zst`); only portable archives (`zip`, `tar.gz`). The helper rejects non-portable assets.
- Only fetch tools when a task declares them in `tools` (or the user asks); never silently install large tools for unrelated work.
- HTTPS GitHub release URLs only; reject any checksum mismatch; never download from forks/mirrors.
- Keep tools inside `System/Software/` (portable, no admin installs); do not overwrite unrelated files.
- Tools are optional; if a tool is missing and the network is unavailable, note it in the task and fall back to an allowed alternative (e.g. Excel) or ask/BLOCK.
