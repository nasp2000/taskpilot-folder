# TaskPilot native tests (PowerShell only)

No Node, Python, browser or admin. Runs on Windows PowerShell 5.1 and pwsh 7 (Linux/Raspberry Pi).

```powershell
# Windows
powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\tests\Test-TaskPilot.ps1
# Linux / Raspberry Pi
pwsh -NoProfile -File System/tests/Test-TaskPilot.ps1
```

`-KeepTemp` keeps the temporary test roots; `-Root <path>` tests another TaskPilot folder. The suite copies the folder to
temporary directories and covers: static layout/JSON blocks/script parsing, CLI board/MCP/review/handover/agents, fake-CLI
runner (success/review/failure/timeout/models), watcher routing, web auth/save/conflict/agent APIs, bridge background run,
scheduler dry-run + fake cron sandbox, self-update with local archive (merge/backups/protected data), portable paths, the native Tarefas importer and the first-use tools policy. GitHub Actions runs the same suite on Linux and Windows (`.github/workflows/native-tests.yml`).
