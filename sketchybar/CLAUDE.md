# CLAUDE.md

## Overview

This is a SketchyBar configuration written in Lua - a customizable macOS status bar positioned at the bottom of the
screen. The configuration includes widgets for system monitoring (CPU, battery, WiFi), a per-display window strip
(driven by Hammerspoon), media controls, and various system indicators.

## Key Development Commands

### Build System

```bash
make -C helpers/                    # Build all C helper programs
make -C helpers/event_providers/    # Build CPU and network monitoring binaries
sketchybar --reload                 # Reload configuration after changes
```

### Development Workflow

```bash
# After modifying Lua files
sketchybar --reload

# After modifying C helpers
make -C helpers/ && sketchybar --reload

# Debug configuration issues
sketchybar --query bar             # Check bar configuration
sketchybar --query default         # Check default item settings
```

## Bar Layout

The bottom bar layout flows: window strip → (center) → Media controls → System
widgets (WiFi, Battery, CPU, Volume) → Calendar/Menu

## Window Strip

Each display shows a single space, so the strip lists the windows on that display — one entry per app, with an app's
extra windows kept hidden. A hairline in the app's own icon color sits on the bar's top border to mark the focused app. On a focus
change the hairline slides from the old app to the new one, and blends between the two colors.
`helpers/spaces/stripe.lua` owns that hairline. It is a separate item with no icon and no label, because
SketchyBar animates every property that changes while an item's background moves.

Hammerspoon owns the window state. On every window event it writes
`~/.cache/sketchybar-windows.json` (`id`, `app`, `display`, `focused`) and fires
`sketchybar --trigger hs_windows_changed`; `helpers/spaces/windows.lua` reads it back. Clicking an entry calls
`hs -c 'hsFocusWindow(<id>)'`.

The producer is `hammerspoon/sbwindows.lua` (deployed to `~/.config/hammerspoon`), started from its `init.lua`,
which also defines the `hsFocusWindow` global the click scripts call. `display` is a CGDirectDisplayID that
`helpers/spaces/bar.lua` maps to an arrangement id. Change the JSON shape on one side and you must change the other:
with no producer running, the strip silently keeps drawing whatever the cache file last held.

When the strip would run under the widgets, `helpers/spaces/fit.lua` shortens it per display: every app's name,
then only the focused app's name, then icons only. It refits on each window change and every 5 seconds, since the
widgets change width too.

## App Icons

Strip icons come from sketchybar-app-font, installed from its GitHub releases to `~/Library/Fonts`.
`helpers/app_icons.lua` reads the app → glyph mapping from the font's own `APPM` meta table, as the font's README
recommends, so updating the font is all it takes to get new icons. Icons not released upstream yet are SVGs in
`helpers/app_font`, added to the installed font by `add_glyphs.py` (rerun after every font update) and mapped in
`PENDING` at the top of `app_icons.lua`. Once a release has one, delete its SVG and its `PENDING` entry. Restart
sketchybar (`brew services restart sketchybar`) after changing the font: a reload keeps the old glyphs.

## Testing Guidelines

- **Verification Process**:
    * Check your test results precisely with screenshots
    * Annotate screenshots to prove your conclusion
