# Repository Guidelines

## Project Structure & Module Organization

This directory is the AeroSpace module in the larger dotfiles repository.

- `aerospace.toml` defines workspaces, AZERTY key mappings, window rules, and SketchyBar callbacks.
- `focus-app-window.sh` validates dependencies and dispatches up/down window-cycling within the focused app.
- `focus-workspace-app.sh` cycles focus between apps in the current workspace (left/right).

Runtime binaries, state, locks, and logs belong under `${TMPDIR}`; do not add them to the repository.

## Build, Test, and Development Commands

Run from this directory on macOS:

```sh
bash -n focus-app-window.sh
bash -n focus-workspace-app.sh
aerospace reload-config
```

These commands validate Bash scripts and apply configuration. For live checks, run `./focus-app-window.sh up|down` (within focused app) or `./focus-workspace-app.sh left|right` (between apps). From the repository root, `./install` installs the complete dotfiles setup.

## Coding Style & Naming Conventions

Use four-space indentation in Bash and preserve existing TOML alignment. Bash variables and functions use `snake_case`. Quote shell expansions, retain `set -euo pipefail`, and keep behavior focused. No formatter is configured, so match surrounding code and keep diffs focused.

## Testing Guidelines

Validate Bash scripts with `bash -n` before committing. Test window-cycling manually by using the scripts with multiple windows open in a single app and verify wrapping behavior at both ends.

## Commit & Pull Request Guidelines

History favors concise, imperative subjects, often with Conventional Commit scopes: `feat(aerospace):`, `refactor(sketchybar):`, or `chore(zsh):`. Keep commits single-purpose. Pull requests should explain user-visible behavior, list automated and manual checks, call out shortcut or dependency changes, and include a screenshot or recording for panel UI work. Link relevant issues when available.

## Configuration Safety

Never commit credentials or `${TMPDIR}` artifacts. Treat absolute paths in `aerospace.toml` as machine-specific and document portability implications when changing them.
