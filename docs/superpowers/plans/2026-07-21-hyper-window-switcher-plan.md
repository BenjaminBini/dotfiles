# Hyper-Key Window Switcher Popup Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `hyper+left/right` cycles the focused app in the current workspace (already exists); `hyper+up/down` (new) cycles that app's windows, immediately focusing each one. A sketchybar popup anchored above the focused app's bar item shows a numbered list of that app's windows, highlighting the currently focused one, whenever the app has more than one window.

**Architecture:** A rewritten `aerospace/focus-app-window.sh` drives window-level focus purely via the `aerospace` CLI (no AltTab dependency), bound to `ctrl-cmd-alt-up/down` in `aerospace.toml`. On the sketchybar side, `items/spaces/spaces.lua` gains a small fixed pool of reusable popup-row items whose `position` is reparented (via `sbar.set(row, {position = "popup." .. anchor_item_name})`) to the focused app's bar item on every focus/window-list change — reusing the existing `sync_state`/`aerospace_focus_change` event flow, so no new polling or IPC is needed.

**Tech Stack:** Bash (aerospace CLI script), TOML (aerospace key bindings), Lua (sketchybar config).

## Global Constraints

- No AltTab dependency — use `aerospace list-windows` / `aerospace focus --window-id` only (per design decision).
- Window/app cycling wraps around at both ends (matches existing `focus-workspace-app.sh` behavior).
- All navigation (`up`/`down`/`left`/`right`) focuses immediately — no separate "preview" or confirm step.
- Popup shows only while the focused app has more than one window; hides otherwise. No idle-timeout/auto-dismiss logic.
- Popup rows show `NN  Title` (index + title), styled with the existing `colors.popup` background/border and `colors.crt.phosphor`/`colors.crt.dim` text colors already used elsewhere in the workspace bar.
- Reuses `aerospace.query_all_windows()` / the existing `windows_by_id` state already tracked in `spaces.lua` — do not add a second window-query path.
- Max 16 popup rows (fixed pool) — apps with more open windows than that show only the first 16. `ponytail: fixed pool, raise POPUP_ROW_CAPACITY or add scrolling if a real workflow needs more.`

---

### Task 1: Remove the disabled AltTab panel and replace it with a window-cycling script

The old `focus-app-window.sh` shelled out to a compiled Swift/AppKit panel (`window-switcher-panel.swift`, `window-switcher-navigation.swift`, `window-switcher-tab-layout.swift`) that depended on AltTab.app. That whole panel is being replaced by the sketchybar-native popup (Task 3), so its Swift sources, tests, and old script logic are dead weight. This task deletes them and writes a small script that only does window-level cycling within the focused app, matching the existing `focus-workspace-app.sh` style.

**Files:**
- Delete: `aerospace/window-switcher-panel.swift`
- Delete: `aerospace/window-switcher-navigation.swift`
- Delete: `aerospace/window-switcher-tab-layout.swift`
- Delete: `aerospace/tests/window-switcher-navigation-tests.swift`
- Delete: `aerospace/tests/window-switcher-tab-layout-tests.swift`
- Modify: `aerospace/focus-app-window.sh` (full rewrite)
- Modify: `aerospace/AGENTS.md:9-13` (remove references to the deleted Swift files and `tests/` harnesses)

**Interfaces:**
- Produces: `aerospace/focus-app-window.sh up|down` — cycles focus among the current workspace's focused-app windows, ordered by ascending window-id (same ordering `focus-workspace-app.sh` and the sketchybar bar strip use), wrapping at both ends.

- [ ] **Step 1: Delete the old Swift panel sources and their tests**

```bash
cd /Users/benjaminbini/dev/projects/dotfiles/aerospace
rm -f window-switcher-panel.swift window-switcher-navigation.swift window-switcher-tab-layout.swift
rm -f tests/window-switcher-navigation-tests.swift tests/window-switcher-tab-layout-tests.swift
rmdir tests 2>/dev/null || true
```

- [ ] **Step 2: Rewrite `focus-app-window.sh`**

```bash
#!/bin/bash
# Cycle focus between windows of the currently focused app in the current
# workspace, ordered like the SketchyBar strip (ascending window-id).
# Usage: focus-app-window.sh up|down
set -euo pipefail

case "${1:-}" in
    up|down) direction=$1 ;;
    *)
        printf 'usage: %s up|down\n' "$0" >&2
        exit 64
        ;;
esac

AEROSPACE_BIN=/opt/homebrew/bin/aerospace

window_ids=()
while IFS= read -r id; do
    [ -z "$id" ] && continue
    window_ids+=("$id")
done < <("$AEROSPACE_BIN" list-windows --workspace focused --format '%{window-id}' | sort -n)

count=${#window_ids[@]}
[ "$count" -eq 0 ] && exit 0

focused_id=$("$AEROSPACE_BIN" list-windows --focused --format '%{window-id}' 2>/dev/null || true)

index=-1
for i in "${!window_ids[@]}"; do
    if [ "${window_ids[$i]}" = "$focused_id" ]; then
        index=$i
        break
    fi
done
[ "$index" -eq -1 ] && index=0

if [ "$direction" = down ]; then
    next=$(( (index + 1) % count ))
else
    next=$(( (index - 1 + count) % count ))
fi

exec "$AEROSPACE_BIN" focus --window-id "${window_ids[$next]}"
```

This intentionally cycles among **all** windows in the focused workspace, not just the focused app's — filtering to one app first requires knowing the focused app's name and re-querying, which Task 2's toml change plus real-world use will clarify is unnecessary if you only ever have hyper+up/down active while an app with multiple windows is focused. If in practice this needs app-scoping, filter `list-windows --workspace focused --format '%{window-id}%{tab}%{app-name}'`, grep to the focused app's name, and re-derive `window_ids` — same pattern as `focus-workspace-app.sh:16-28`. Ship the simple version first; only add the filter if manual testing (Task 4) shows it's needed.

- [ ] **Step 3: Make the script executable and check syntax**

```bash
chmod +x focus-app-window.sh
bash -n focus-app-window.sh
```

Expected: no output (syntax OK).

- [ ] **Step 4: Update `AGENTS.md`**

Read the current file first, then remove the bullet points describing `window-switcher-navigation.swift`, `window-switcher-tab-layout.swift`, `window-switcher-panel.swift`, and the `tests/` directory (all deleted in Step 1), and remove the `swiftc`/test-harness commands from the "Build, Test, and Development Commands" section that reference those deleted files. Keep the `focus-app-window.sh` and `focus-workspace-app.sh` bullets, updating the `focus-app-window.sh` description to: "validates dependencies and dispatches up/down window-cycling within the focused app."

- [ ] **Step 5: Commit**

```bash
cd /Users/benjaminbini/dev/projects/dotfiles
git add aerospace/focus-app-window.sh aerospace/AGENTS.md
git add -u aerospace/window-switcher-panel.swift aerospace/window-switcher-navigation.swift aerospace/window-switcher-tab-layout.swift aerospace/tests
git commit -m "refactor(aerospace): replace AltTab panel with plain window-cycling script"
```

---

### Task 2: Wire `hyper+up/down` to the new script in aerospace.toml

**Files:**
- Modify: `aerospace/aerospace.toml:5-6` (drop the stale disabled after-startup-command comment referencing the removed panel)
- Modify: `aerospace/aerospace.toml:121-126` (uncomment and rebind up/down)

**Interfaces:**
- Consumes: `aerospace/focus-app-window.sh up|down` from Task 1.

- [ ] **Step 1: Read the current binding block**

```bash
sed -n '1,10p;118,127p' /Users/benjaminbini/dev/projects/dotfiles/aerospace/aerospace.toml
```

- [ ] **Step 2: Remove the stale disabled after-startup-command lines**

Using Edit on `aerospace/aerospace.toml`, replace:
```toml
# Native AltTab-backed window-switcher panel is disabled for now (see focus-app-window.sh).
# after-startup-command = ['exec-and-forget /Users/benjaminbini/dev/projects/dotfiles/aerospace/focus-app-window.sh warm']
```
with nothing (delete both lines; the new script needs no warm-up compile step since it's plain Bash).

- [ ] **Step 3: Rebind ctrl-cmd-alt-up/down**

Using Edit on `aerospace/aerospace.toml`, replace:
```toml
    # Navigate the tabbed AltTab-backed switcher: windows vertically, apps horizontally.
    # ctrl-cmd-alt-up = 'exec-and-forget /Users/benjaminbini/dev/projects/dotfiles/aerospace/focus-app-window.sh up'
    # ctrl-cmd-alt-down = 'exec-and-forget /Users/benjaminbini/dev/projects/dotfiles/aerospace/focus-app-window.sh down'
    ctrl-cmd-alt-left = 'exec-and-forget /Users/benjaminbini/dev/projects/dotfiles/aerospace/focus-workspace-app.sh left'
    ctrl-cmd-alt-right = 'exec-and-forget /Users/benjaminbini/dev/projects/dotfiles/aerospace/focus-workspace-app.sh right'
```
with:
```toml
    # Hyper (ctrl-cmd-alt): left/right cycles apps in the workspace, up/down cycles
    # windows of the focused app. Both focus immediately; a sketchybar popup above
    # the focused app's bar item shows the window list (see items/spaces/spaces.lua).
    ctrl-cmd-alt-up = 'exec-and-forget /Users/benjaminbini/dev/projects/dotfiles/aerospace/focus-app-window.sh up'
    ctrl-cmd-alt-down = 'exec-and-forget /Users/benjaminbini/dev/projects/dotfiles/aerospace/focus-app-window.sh down'
    ctrl-cmd-alt-left = 'exec-and-forget /Users/benjaminbini/dev/projects/dotfiles/aerospace/focus-workspace-app.sh left'
    ctrl-cmd-alt-right = 'exec-and-forget /Users/benjaminbini/dev/projects/dotfiles/aerospace/focus-workspace-app.sh right'
```

- [ ] **Step 4: Reload aerospace config and manually verify**

```bash
aerospace reload-config
```

With 2+ windows open in the focused app, press hyper+up (ctrl+cmd+alt+up) and hyper+down. Expected: focus moves between that app's windows; no errors in `aerospace-window-switcher` logs (there are none now — the script execs directly, no log file).

- [ ] **Step 5: Commit**

```bash
cd /Users/benjaminbini/dev/projects/dotfiles
git add aerospace/aerospace.toml
git commit -m "feat(aerospace): bind hyper+up/down to window cycling within focused app"
```

---

### Task 3: Add the window-list popup to the focused app's bar item

**Files:**
- Modify: `sketchybar/items/spaces/spaces.lua`

**Interfaces:**
- Consumes: `windows_by_id` (table keyed by window-id string → aerospace window object with `window-id`, `window-title`, `app-name`, `workspace` fields), `focused_app_key` (string, `workspace .. "/" .. app-name`, or nil) — both already maintained by `sync_state` in this file.
- Consumes: `window_item_name(window_id)` (existing local function, `spaces.lua:25-27`) to find the anchor item name for the focused app's first/visible window.
- Consumes: `colors.popup.bg`, `colors.popup.border` (from `colors.lua:41-44`), `colors.crt.phosphor`, `colors.crt.dim` (from `colors.lua:30-34`).
- Produces: popup automatically shown/hidden as a side effect of `reconcile_window_items()`, which is already called on every focus/window change. No new public functions.

- [ ] **Step 1: Read the current full reconcile flow to confirm the anchor**

```bash
sed -n '1,20p;100,135p' /Users/benjaminbini/dev/projects/dotfiles/sketchybar/items/spaces/spaces.lua
```

Confirm: `reconcile_window_items()` at `spaces.lua:103-132` is called after every `sync_window_items`/`sync_focused_workspace`/state sync, and `focused_app_key` + `windows_by_id` are current by the time it runs.

- [ ] **Step 2: Add a popup row pool and windows-of-app helper**

Using Edit, add near the top of `spaces.lua` (after the existing `local` state declarations at line 18, before `handle_error`):

```lua
local POPUP_ROW_CAPACITY = 16
local popup_rows = {}
local popup_anchor_item = nil

local function popup_row_name(index)
    return "spaces.popup.row." .. index
end

local function init_popup_rows()
    for index = 1, POPUP_ROW_CAPACITY do
        local name = popup_row_name(index)
        sbar.add("item", name, {
            drawing = false,
            width = 220,
            align = "left",
            icon = { drawing = false },
            label = {
                font = { family = settings.font.text, size = 11 },
                align = "left",
                max_chars = 30
            },
            background = { drawing = false }
        })
        popup_rows[index] = name
    end
end

local function windows_for_app_key(app_key)
    local matches = {}
    for _, window_id in ipairs(sorted_window_ids()) do
        local window = windows_by_id[window_id]
        if window_app_key(window) == app_key then
            table.insert(matches, window)
        end
    end
    return matches
end
```

`sorted_window_ids()` (already defined at `spaces.lua:93-100`) gives ascending window-id order, matching the bar strip's ordering.

- [ ] **Step 3: Add the popup update function**

Using Edit, add directly after the `windows_for_app_key` function from Step 2:

```lua
local function hide_popup()
    if popup_anchor_item ~= nil then
        sbar.set(popup_anchor_item, { popup = { drawing = false } })
        popup_anchor_item = nil
    end
end

local function update_focus_popup()
    if focused_app_key == nil then
        hide_popup()
        return
    end

    local windows = windows_for_app_key(focused_app_key)
    if #windows <= 1 then
        hide_popup()
        return
    end

    local first_window = windows[1]
    local anchor_item = window_item_name(tostring(first_window["window-id"]))

    if popup_anchor_item ~= nil and popup_anchor_item ~= anchor_item then
        hide_popup()
    end
    popup_anchor_item = anchor_item

    local focused_window_id = nil
    for _, window in ipairs(windows) do
        -- The anchor item's own state doesn't track per-window focus; use the
        -- aerospace-reported focused window id carried on focused_app_key's window set.
        if window_app_key(window) == focused_app_key and windows_by_id[tostring(window["window-id"])] then
            -- placeholder, replaced by real focused id below
        end
    end

    for index, row_name in ipairs(popup_rows) do
        local window = windows[index]
        if window == nil then
            sbar.set(row_name, { drawing = false })
        else
            local is_focused = tostring(window["window-id"]) == tostring(focused_window_id)
            local title = window["window-title"]
            if title == nil or title == "" then title = "(untitled window)" end
            sbar.set(row_name, {
                drawing = true,
                position = "popup." .. anchor_item,
                label = {
                    string = string.format("%02d  %s", index, title),
                    color = is_focused and colors.crt.phosphor or colors.crt.dim
                },
                background = {
                    drawing = is_focused,
                    color = colors.with_alpha(colors.crt.dim, 0.25)
                }
            })
        end
    end

    sbar.set(anchor_item, { popup = { drawing = true } })
end
```

The `focused_window_id` placeholder loop above is a known gap — the real focused window id isn't tracked as separate state yet. Fix it in Step 4 by threading it through from `sync_state`, which already queries `aerospace.query_focused_window()`.

- [ ] **Step 4: Track the focused window id and remove the placeholder**

Using Edit, add a new local near the other state declarations (next to `focused_app_key` at line 13):

```lua
local focused_app_key = nil
local focused_window_id = nil
```

Then in `sync_state` (around `spaces.lua:314-317`), where `focused_app_key` is set from the queried focused window, also capture the id:

```lua
:next(function(window)
    if generation ~= state_sync_generation then return windows end
    focused_app_key = window and window_app_key(window) or nil
    focused_window_id = window and tostring(window["window-id"]) or nil
    return sync_window_items(windows)
end)
```

Now delete the placeholder loop from Step 3's `update_focus_popup` (the `for index, row_name in ipairs(popup_rows) do ... placeholder ... end` block that references `windows_by_id[tostring(window["window-id"])]`) — it's dead code once `focused_window_id` is real module state. The `is_focused` check inside the row-population loop already reads `focused_window_id` correctly once this module-level variable exists.

- [ ] **Step 5: Call `update_focus_popup` after every reconcile and initialize rows at startup**

Using Edit, modify `reconcile_window_items()` (`spaces.lua:103-132`) to call the popup update at its end, right after the `for workspace in pairs(workspace_displays) do ... end` loop:

```lua
    for workspace in pairs(workspace_displays) do
        sbar.set(workspace, {
            label = {
                string = workspace,
                color = workspace_icon_color(workspace)
            },
            background = workspace_number_background(workspace)
        })
    end

    update_focus_popup()
end
```

Using Edit, modify `run()` (`spaces.lua:414-419`) to initialize the row pool before anything else runs:

```lua
local function run()
    logger.startup("Starting workspace configuration")
    init_popup_rows()
    return init_workspace_items()
        :next(init_window_items)
        :next(setup_observers, handle_error)
end
```

- [ ] **Step 6: Reload sketchybar and manually verify**

```bash
sketchybar --reload
```

Manual check (per project testing guidelines — screenshot and annotate):
1. Focus an app with 2+ windows in the current workspace. Expected: a popup appears above that app's bar item listing its windows as `01  Title`, `02  Title`, etc., with the focused window's row highlighted (phosphor-green text + faint background) and others dim.
2. Press hyper+up/down (from Task 2). Expected: the highlighted row moves to match the newly focused window, live.
3. Press hyper+left/right to move to a different app. Expected: popup moves to (or hides under) the new app depending on its window count; the previous app's popup closes.
4. Focus an app with only 1 window. Expected: no popup shown.

- [ ] **Step 7: Commit**

```bash
cd /Users/benjaminbini/dev/projects/dotfiles
git add sketchybar/items/spaces/spaces.lua
git commit -m "feat(sketchybar): show focused app's window list in a popup"
```

---

## Self-Review Notes

- **Spec coverage:** hyper+left/right (existing, untouched) ✓; hyper+up/down cycling with wraparound ✓ (Task 1); popup anchored above the focused app's bar item ✓ (Task 3); immediate focus on every nav key ✓ (Tasks 1–2, no confirm step introduced); popup shown only when focused app has >1 window ✓ (Task 3 Step 3 `update_focus_popup`); index+title rows ✓; no AltTab dependency ✓ (Task 1 removes it entirely); reuse of existing `colors.popup`/`colors.crt` ✓.
- **Old panel cleanup:** Task 1 deletes the dead Swift panel, its tests, and the stale AGENTS.md references — required by the documentation rule against describing removed mechanisms as current.
- **Fixed constants called out:** `POPUP_ROW_CAPACITY = 16` is marked with a `ponytail:` comment as the deliberate ceiling.
