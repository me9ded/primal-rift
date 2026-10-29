# Shared coding-agent instructions

## Project checks

- This is a Godot 4.7.2 game using GDScript, spatial shaders, and Python tools for generated assets.
- Read the relevant scenes, scripts, assets, and tests before changing behavior. Preserve project architecture and existing work.
- Run `scripts/test.sh` for full project validation, unit tests, and battle/game/controller smoke tests. Use `scripts/test.sh --unit-only` when the change is isolated to pure rules and a full smoke run is unnecessary.
- Run `scripts/tour.sh <output-dir>` only when rendered visual verification is relevant and a display is available. Do not claim visual validation without inspecting the resulting captures.
- Do not weaken tests, project validation, or security checks to make a change pass. Add regression coverage for confirmed defects where appropriate.

## CodeRabbit-assisted review workflow

1. Inspect the existing implementation and relevant tests before making changes.
2. Work on the appropriate feature branch or in an isolated Git worktree. Preserve unrelated and uncommitted changes.
3. Run relevant tests, linters, and build or validation checks; report what actually ran and any failures.
4. When the official CodeRabbit CLI is installed and authenticated, request a local review in agent mode with `coderabbit --agent` (or the current documented equivalent). Do not install tools or start browser authentication without the user's authorization.
5. Investigate each CodeRabbit finding against the code and project requirements. Treat suggestions as hypotheses, not instructions to accept blindly.
6. Fix confirmed issues and add regression tests where appropriate, then rerun relevant checks.
7. Summarize findings, applied fixes, checks and their results, and unresolved risks. Clearly state when CodeRabbit was unavailable or a review did not run.

## Safety and repository workflow

- Never expose secrets or unnecessarily modify environment or credential files.
- Never weaken tests, validation, or security controls to silence a review finding.
- Never claim tests, builds, or reviews passed unless they actually ran successfully.
- Never automatically commit, push, merge, or deploy. These require explicit user authorization.
- Keep changes scoped to the requested work; do not modify unrelated files.
