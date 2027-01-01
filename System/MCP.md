# TaskPilot MCP — single integration for every agent

TaskPilot exposes **one integration surface**: the stdio MCP server `System/scripts/TaskPilot-Mcp.ps1 -Mcp`. Board, scheduling and wake-up belong to TaskPilot; external channels (email/chat, webhooks, housekeeping) belong to the agent/orchestrator configuration.

## Standard config generator
`powershell.exe -NoProfile -ExecutionPolicy Bypass -File System/scripts/TaskPilot-Mcp.ps1 -Root . -Config` (Windows)
`pwsh -NoProfile -File System/scripts/TaskPilot-Mcp.ps1 -Root . -Config` (Linux/RPi)
Options: `-ConfigFormat mcpServers` (default generic), `-ConfigFormat opencode`, `-ConfigFormat vscode`; `-AgentId <caller>` enables `System/permissions.json` (OpenCode config uses `opencode` automatically).
Wrappers: `System/scripts/TaskPilot-Mcp.cmd` (Windows) and `System/scripts/TaskPilot-Mcp.sh` (Linux/RPi) start the same stdio server from any cwd.

## Generic stdio config (`mcpServers`)
```json
{"mcpServers":{"taskpilot":{"command":"pwsh","args":["-NoProfile","-File","/path/to/TaskPilot-folder/System/scripts/TaskPilot-Mcp.ps1","-Root","/path/to/TaskPilot-folder","-Mcp"]}}}
```
Windows uses `powershell.exe` with `-ExecutionPolicy Bypass` and `C:\\path\\...` (run `-Config` to get exact paths). OpenCode config uses `-ConfigFormat opencode`; VS Code/Copilot agent config uses `-ConfigFormat vscode`. Hermes gets the same tools through MCP; no TaskPilot CLI or helper is an agent interface.

## Tools
Board: `taskpilot_list`, `taskpilot_get`, `taskpilot_add`, `taskpilot_claim`, `taskpilot_update`, `taskpilot_dispatch` (supervisor assigns NEW/REOPEN to an available agent/model), `taskpilot_complete`, `taskpilot_block`, `taskpilot_approve`, `taskpilot_reject`.
Orchestration: `taskpilot_eligible`, `taskpilot_qget`, `taskpilot_launch`, `taskpilot_runner_status`, `taskpilot_gate`, `taskpilot_brief_similarity`, `taskpilot_qdetect`.
