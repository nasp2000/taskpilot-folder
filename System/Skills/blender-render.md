# Skill — Blender (portable images/video rendering)

- **Tool:** Blender (free/open-source, portable from `https://download.blender.org/release/` — Windows x64 `.zip`, Linux x64 `.tar.xz`; on Raspberry Pi OS the system Blender is usually already installed and the helper skips downloading).
- **Install on demand (only if missing):**
  - Windows: `System\scripts\Get-TaskPilotTools.cmd -Tool Blender`
  - Linux/RPi: `System/scripts/Get-TaskPilotTools.sh -Tool Blender`
  - The helper verifies `SHA256` from `blender-<version>.sha256`, extracts the portable archive under `System/Software/blender/` (no installer, no admin), writes `System/Software/blender.json` and refreshes `System/Software/mcp.json`. If Blender is already installed on the system (`/usr/bin/blender`, Program Files, PATH), it downloads nothing.
  - Read `System/Software/blender.json` → `executable` for the exact binary path (relative to the TaskPilot folder); use the absolute path in `System/Software/mcp.json` → `blenderCli` for commands.
- **Headless rendering (always available, no GUI):**
  - Single frame: `"<blender>" --background scene.blend --render-output "System/Temp/render/frame_" --render-format PNG --render-frame 1` (or `-o <prefix> -F PNG -f 1`).
  - Animation/images sequence: `--background scene.blend -o "System/Temp/render/frame_####" -F PNG -a` (or `-f 1-10`); for a video directly set Blender output FFmpeg (`-F FFMPEG` with the scene's encoding settings) or render PNG frames and encode with the local ffmpeg engine (`~/ffmpeg-skill` on this Pi).
  - Scripted geometry/renders: `--background --python script.py` (write generated `.blend`/PNG/MP4 under `System/Temp/` first, deliver only finished files to `Done/`).
  - Do not run GUI Blender for headless tasks; use `--background`. On Pi/Linux without a display, `--background` works; EEVEE may need GPU/EGL — use Cycles CPU or Workbench when EEVEE fails.
- **MCP:** if the `blender-mcp` server is installed, `System/Software/mcp.json` includes a `blender` entry (absolute path). That server needs a running Blender with the matching add-on/socket; the portable Blender in `System/Software/blender/` is enabled by installing the add-on inside Blender's user config. When MCP cannot connect, fall back to the `--background` CLI above (works everywhere).
- **Deliverables:** keep scripts, `.blend` if requested, rendered PNG/MP4 under `Done/<folder>/T<n>_*`; intermediate frames only in `System/Temp/`; list what was rendered and any untested GPU path.
