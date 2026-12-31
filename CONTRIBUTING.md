# Contributing to TaskPilot-folder

Thanks for helping develop TaskPilot-folder. Contributions go through GitHub: open an issue first for bugs or feature ideas, then send a focused pull request against `main`.

## Ground rules

- Keep TaskPilot portable: Windows PowerShell 5.1 and PowerShell 7 on Linux/Raspberry Pi, no admin rights, no new runtime dependencies (no Python/Node required by the product).
- Preserve user data: tasks/settings in `System/index.html`, `Work/`/`Done/`, state, logs, tools, skills and backups. Updates must keep these safe.
- Keep the board UI clean: no OS/scheduler names in visible strings; optional controls stay collapsed; Copilot-only UI must not appear when another agent is active.
- Keep docs short and practical. Update docs/tests together with behavior changes.
- Never commit secrets, tokens, personal task data, private paths or `System/Software/` binaries. Use placeholders in examples.
- Keep local changes small and explain anything that affects updates, scheduling, security or data compatibility.

## GitHub workflow

1. Fork `nasp2000/taskpilot-folder` (or use a branch if you have write access).
2. Create a branch from `main`: `git checkout -b fix/short-description` or `feature/short-description`.
3. Make one focused change, with a native test for new non-trivial logic or a regression test for a bug.
4. Run the native suite locally:
   - Linux/RPi: `pwsh -NoProfile -File System/tests/Test-TaskPilot.ps1`
   - Windows: `powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\tests\Test-TaskPilot.ps1`
5. Commit with a clear message, push your branch and open a pull request to `main`.
6. In the PR description include: what changed, why, how it was tested, and any user-visible or update risk. Link related issues.
7. CI (`.github/workflows/native-tests.yml`) must pass on both Linux pwsh 7 and Windows PowerShell 5.1. A maintainer reviews and merges; do not force-push `main` or rewrite shared history.

## Issues and security

- Search existing issues before opening a new one; include reproduction steps, OS/PowerShell version and expected/actual behavior.
- Report security problems privately through GitHub Security Advisories for the repository, not in a public issue. Never paste credentials or personal task content.
- Feature requests should describe the workflow and constraints (Windows, Linux/RPi, offline/no-admin) rather than only a UI sketch.

## License

By contributing you agree that your contribution is licensed under the repository's MIT License.
