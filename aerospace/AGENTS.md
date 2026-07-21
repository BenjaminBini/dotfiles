# Repository Guidelines

## Project Structure & Module Organization

This directory is the AeroSpace module in the larger dotfiles repository.

- `aerospace.toml` defines workspaces, AZERTY key mappings, window rules, and SketchyBar callbacks.
- `focus-app-window.sh` validates dependencies, compiles the switcher, and dispatches directional actions.
- `window-switcher-navigation.swift` contains the pure app/window ordering and selection model.
- `window-switcher-tab-layout.swift` fits title-sized tabs into the panel width.
- `window-switcher-panel.swift` provides the AltTab adapter, process locking, state persistence, and AppKit overlay.
- `tests/` contains navigation and tab-layout behavior harnesses.

Runtime binaries, state, locks, and logs belong under `${TMPDIR}`; do not add them to the repository.

## Build, Test, and Development Commands

Run from this directory on macOS:

```sh
bash -n focus-app-window.sh
swiftc -typecheck window-switcher-navigation.swift window-switcher-tab-layout.swift window-switcher-panel.swift
swiftc window-switcher-navigation.swift tests/window-switcher-navigation-tests.swift -o "${TMPDIR:-/tmp}/window-switcher-tests" && "${TMPDIR:-/tmp}/window-switcher-tests"
swiftc window-switcher-tab-layout.swift tests/window-switcher-tab-layout-tests.swift -o "${TMPDIR:-/tmp}/window-switcher-layout-tests" && "${TMPDIR:-/tmp}/window-switcher-layout-tests"
./focus-app-window.sh warm
aerospace reload-config
```

These commands validate Bash, type-check Swift, run behavior tests, compile the optimized cached panel, and apply configuration. AltTab must be installed at `/Applications/AltTab.app`. For live checks, run `./focus-app-window.sh up|down|left|right`. From the repository root, `./install` installs the complete dotfiles setup.

## Coding Style & Naming Conventions

Use four-space indentation in Bash and Swift, and preserve existing TOML alignment. Bash variables and functions use `snake_case`; Swift types use `UpperCamelCase` and members use `lowerCamelCase`. Prefer `private` declarations outside the shared navigation model. Quote shell expansions, retain `set -euo pipefail`, and keep directional behavior behind the navigation interface. No formatter is configured, so match surrounding code and keep diffs focused.

## Testing Guidelines

Add behavior-oriented cases to the lightweight Swift harnesses. Name tests as outcomes, such as `pressingLeftFromFirstTabWrapsToLastTab`. Cover navigation, MRU freezing, reconciliation, and tab overflow. Before submitting, run every command above and manually verify rapid repeats, dismissal, and primary-monitor placement.

## Commit & Pull Request Guidelines

History favors concise, imperative subjects, often with Conventional Commit scopes: `feat(aerospace):`, `refactor(sketchybar):`, or `chore(zsh):`. Keep commits single-purpose. Pull requests should explain user-visible behavior, list automated and manual checks, call out shortcut or dependency changes, and include a screenshot or recording for panel UI work. Link relevant issues when available.

## Configuration Safety

Never commit credentials or `${TMPDIR}` artifacts. Treat absolute paths in `aerospace.toml` as machine-specific and document portability implications when changing them.
