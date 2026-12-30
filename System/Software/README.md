# TaskPilot portable tools (free / open-source, no admin)

Optional; core needs none. **Nothing bundled:** at rest only README; tools/manifests (`<tool>.json`)/`mcp.json` created **only on first use**. No committed binaries (`.gitignore`).

## Automatic download (LLM/agent)
Missing **FreePlots**/**SolidCraft** → **don't ask user or download random binaries**: run helper from project root (OS/arch, latest official GitHub release, host asset, SHA-256 vs release checksum, install `System/Software/`; never skip checksum).
- Windows `System\scripts\Get-TaskPilotTools.cmd -Tool FreePlots`; Linux/Raspberry Pi `System/scripts/Get-TaskPilotTools.sh -Tool FreePlots`; also `-Tool SolidCraft`/`-Tool Blender`; add `-DryRun`/`-Force`/`-List`.
- **Already installed = no download:** checks system (`PATH`, `/usr/bin`, `/usr/local/bin`, `~/.local/bin`, `~/.local/solidcraft/bin`, Windows `Program Files`/`LocalAppData`) or `System/Software/` copy+manifest → `already installed ... (nothing downloaded)`, exits; `-Force` updates local copy only.
- Writes `System/Software/mcp.json` (absolute paths; regenerate after move), `System/Software/freeplots.json`/`System/Software/solidcraft.json` (version, asset, SHA-256, executable rel. root).

## Tool catalogue
**FreePlots** — https://github.com/nasp2000/FreePlots; API `https://api.github.com/repos/nasp2000/FreePlots/releases/latest`. Windows x64 `FreePlots-windows-x86_64.zip` (`FreePlots.exe`) → `System/Software/FreePlots.exe`; Raspberry Pi aarch64 `FreePlots-rpi4-aarch64.zip` (`FreePlots`) → `System/Software/FreePlots`; checksums `SHA256SUMS`; no Linux x86_64 in v0.1.6 (helper reports mismatch). Run `System/Software/FreePlots.exe --mcp ...` (Windows) / `System/Software/FreePlots --mcp ...` (Linux/RPi); guide `System/Skills/freeplots-mcp.md`.

**SolidCraft** — https://github.com/tangency-labs/solidcraft; API `https://api.github.com/repos/tangency-labs/solidcraft/releases/latest`. Headless **CLI** → `System/Software/solidcraft/`, path `System/Software/solidcraft.json`; Windows x64 `solidcraft-cli-<version>-windows-x64.zip` (fallback `solidcraft-<version>-windows-x64-portable.zip`), Windows arm64 `solidcraft-cli-<version>-windows-arm64.zip`, Linux x86_64 `solidcraft-cli-<version>-linux-x86_64.tar.gz`, Linux/RPi aarch64 `solidcraft-cli-<version>-linux-aarch64.tar.gz`; GUI `solidcraft-<version>-windows-x64-portable.zip`; no packages/admin.

**Blender** — https://download.blender.org/release/. Windows x64 `blender-<ver>-windows-x64.zip` (portable) → `System/Software/blender/`, `blender-<ver>.sha256`; Linux x64 `blender-<ver>-linux-x64.tar.xz`; Pi/Linux arm64 no portable build — system `/usr/bin/blender`; manifest `System/Software/blender.json` (`executable` rel. root); `blender --background ...`; guide `System/Skills/blender-render.md`; installed → skip.

## MCP (LLM/agent)
`System/Software/mcp.json` = helper-generated/refreshed `{ "mcp": { ... } }`, absolute paths.
- `taskpilot`: `<powershell.exe or pwsh> -NoProfile [-ExecutionPolicy Bypass] -File <root>/System/scripts/TaskPilot-Mcp.ps1 -Root <root> -Mcp` — board stdio MCP: `taskpilot_list/get/add/claim/update/complete/block/approve/reject`; CLI (`-Command list|get|add|...`, `-Id`/`-Json`); updates `System/index.html` with snapshot+write lock; no downloaded tool.
- `freeplots`: `<FreePlots> --mcp` / `--mcp-http 127.0.0.1:8767 --token ...`; `solidcraft`: `<solidcraft-cli> mcp --allow-path <TaskPilot root>`; `blender`: `<blender-mcp>` when installed (Blender running + add-on/socket), else `blenderCli` with `--background`.

`taskpilot` CLI: `pwsh -NoProfile -File System/scripts/TaskPilot-Mcp.ps1 -Root . -Command list -Json '{"filter":"waiting"}'`. Never approve/reject for user; `REVIEW` waits for human. No credentials in URLs; no secrets in `mcp.json`.

## Weekly update
`System/scripts/Update-TaskPilotTools.ps1` updates locally present `System/Software/` tools via `Get-TaskPilotTools.ps1 -Force -Tool ...` (latest release, SHA-256 verified, portable-only); nothing local → no-op, no network; appends `System/logs/tools-update.log`. Windows: hidden Task Scheduler `TaskPilot-Tools-Update` (`wscript.exe` + `Run-Hidden.vbs` → `Update-TaskPilotTools.ps1`), Sunday 04:00 local, `ToolsUpdateInstalled=true`. Linux/RPi: crontab `# taskpilot:TaskPilot-Tools-Update` (`0 4 * * 0`), removed by `-Remove`. Daily self-update separate (`System/automations/SELF_UPDATE.md`). Manual: `System\scripts\Update-TaskPilotTools.ps1` (Windows PowerShell 5.1) / `pwsh -NoProfile -File System/scripts/Update-TaskPilotTools.ps1`; `-DryRun` previews.

## Rules
- **Portable only:** extract into `System/Software/` — no system install, `sudo`/admin, registry/services. Never download/run installers (`setup.exe`, `.msi`, `.deb`, `.rpm`, `.pkg`, `.pkg.tar.zst`); only portable archives (`zip`, `tar.gz`); helper rejects non-portable assets.
- Fetch only when task declares tool in `tools` (or user asks); no silent large installs. Keep in `System/Software/`; don't overwrite unrelated files. Missing + no network → note in task, fall back to allowed alternative (e.g. Excel) or ask/BLOCK.
