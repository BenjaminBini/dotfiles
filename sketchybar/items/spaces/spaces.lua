local sbar = require("sketchybar")
local app_icons = require("helpers.app_icons")
local bar_helper = require("helpers.spaces.bar")
local colors = require("colors")
local logger = require("logger")
local settings = require("settings")
local stripe = require("helpers.spaces.stripe")
local fit = require("helpers.spaces.fit")
local windows_helper = require("helpers.spaces.windows")

local MINIMUM_APP_COLOR = colors.app_icon_colors["Spotify"]

local focused_app_key = nil
local focused_display = nil
local windows_by_id = {}
local item_drawing = {} -- window id -> whether its item is currently drawn
-- window id -> when its item was added, as a count. SketchyBar lays items out
-- in the order they were added, which is not the order of the window ids once
-- a window has left the strip and come back.
local item_added = {}
local items_added = 0
local icon_colors = {}  -- app name -> contrast-corrected icon color
local state_sync_generation = 0

-- A strip click Hammerspoon has not confirmed yet: { seq, window_id }. Until
-- it is confirmed, window lists written before the click still arrive, and
-- they name the old focused window; see sync_state.
local pending_click = nil
local click_count = 0
local CONFIRM_TIMEOUT = 1.5 -- seconds before an unconfirmed click is given up
local sync_state

local function handle_error(err)
    logger.error("Error: " .. tostring(err))
    return nil
end

local function window_item_name(window_id)
    return "window." .. window_id
end

-- Windows are focused through the WindowServer by a helper that stays
-- running, without Hammerspoon in the way; see
-- helpers/focus_window/focus_window.m. It takes datagrams and answers with the
-- strip_focused and strip_pointer events.
local FOCUS_BIN = "~/.config/sketchybar/helpers/focus_window/bin/focus_window"
local FOCUS_PORT = 47632

local function start_focus_helper()
    sbar.exec("killall focus_window >/dev/null 2>&1; " .. FOCUS_BIN)
end

local function send_to_focus_helper(message)
    sbar.exec(string.format("printf '%%s\\n' '%s' > /dev/udp/127.0.0.1/%d", message, FOCUS_PORT))
end

-- Each display holds a single space, so a window's display is all the grouping
-- there is: one strip entry per app per display.
local function window_app_key(window)
    return tostring(window.display) .. "/" .. window.app
end

-- The contrast correction is a search, and the answer depends only on the app.
local function window_icon_color(window)
    local color = icon_colors[window.app]
    if color == nil then
        color = colors.ensure_minimum_contrast(
            colors.app_icon_colors[window.app] or colors.grey, MINIMUM_APP_COLOR, colors.crt.screen)
        icon_colors[window.app] = color
    end
    return color
end

local function window_icon_font(window)
    local icon = settings.workspace.app_icon
    return {
        family = icon.family,
        style = icon.style,
        size = icon.optical_sizes[window.app] or icon.size
    }
end

local function window_app_label(window)
    local app_name = window.app
    return settings.workspace.app_labels[app_name] or (app_name:gsub("^Microsoft ", ""))
end

local function sorted_window_ids()
    local ids = {}
    for id in pairs(windows_by_id) do
        table.insert(ids, id)
    end
    table.sort(ids, function(a, b) return tonumber(a) < tonumber(b) end)
    return ids
end

-- One item represents each app on a display, even when that app has several
-- windows there; the extra windows stay hidden. Returns the focused app's item
-- and the last item of its display, which together place the focus stripe.
local function reconcile_window_items()
    local seen_apps = {}
    local focused_item, last_focused_display_item, last_added = nil, nil, 0
    local drawn = {}

    for _, window_id in ipairs(sorted_window_ids()) do
        local window = windows_by_id[window_id]
        local app_key = window_app_key(window)
        local visible = not seen_apps[app_key]
        seen_apps[app_key] = true

        local item_name = window_item_name(window_id)
        if visible and window.display == focused_display then
            if item_added[window_id] > last_added then
                last_focused_display_item, last_added = item_name, item_added[window_id]
            end
            if app_key == focused_app_key then
                focused_item = {
                    name = item_name,
                    color = window_icon_color(window)
                }
            end
        end

        -- An item's icon, label and colors are fixed when it is added, so
        -- only its visibility can change here.
        if item_drawing[window_id] ~= visible then
            sbar.set(item_name, { drawing = visible })
            item_drawing[window_id] = visible
        end
        if visible then
            table.insert(drawn, { name = item_name, label = window_app_label(window) })
        end
    end

    -- Shorten the strip where it would run under the widgets.
    local refitted = fit.apply(drawn, focused_item and focused_item.name)

    return focused_item, last_focused_display_item, refitted
end

-- The window of click seq has the focus: the stripe can follow it.
local function click_focused(seq)
    if pending_click == nil or pending_click.seq ~= seq then return end
    pending_click.focused = true
    local window = windows_by_id[pending_click.window_id]
    if window == nil then return end

    focused_app_key, focused_display = window_app_key(window), window.display
    local focused_item, last_item_name = reconcile_window_items()
    stripe.place(focused_item, last_item_name, focused_display)
end

-- A click switches the window first, and directly: the focus_window helper
-- asks the WindowServer, and the stripe follows on its strip_focused event.
--
-- Every click carries a growing number. The callback of a click that a later
-- one has replaced does nothing, so quick clicks end on the last app clicked.
-- Hammerspoon echoes the number with its window lists, which tells a list
-- written before the click from one written after; see sync_state.
local function focus_window(window_id)
    if windows_by_id[window_id] == nil then return end

    click_count = click_count + 1
    local seq = os.time() * 1000 + click_count % 1000
    pending_click = { seq = seq, window_id = window_id }

    send_to_focus_helper(window_id .. " " .. seq)

    -- With no list from Hammerspoon after the click, go back to its last one.
    sbar.delay(CONFIRM_TIMEOUT, function()
        if pending_click == nil or pending_click.seq ~= seq then return end
        -- Not even the helper answered: it is gone, start it for the next click.
        if not pending_click.focused then
            logger.warning("focus_window did not answer, restarting it")
            start_focus_helper()
        end
        pending_click = nil
        sync_state(seq)
    end)
end

-- readings: the pointer's x on the whole desktop and on its own screen.
local function stripe_click_at(live, readings)
    -- SketchyBar's rects and the pointer must be in the same coordinates:
    -- keep the reading that falls on the stripe, which the click just hit.
    local x = nil
    for _, reading in ipairs(readings) do
        if x == nil or (reading >= live.x and reading <= live.x + live.width) then x = reading end
    end
    if x == nil then return end

    for window_id, drawn in pairs(item_drawing) do
        local rect = drawn and stripe.item_rect(window_item_name(window_id))
        if rect and rect.display == live.display and x >= rect.x and x < rect.x + rect.width then
            return focus_window(window_id)
        end
    end
end

-- The stripe's window lies over the focused app and, during a slide, over the
-- apps it passes, and it takes their clicks. A click on it goes to the app
-- under the pointer, not to the app the stripe is heading to.
local stripe_clicked_at = nil -- the stripe's rect when it was clicked

stripe.on_click = function()
    stripe_clicked_at = stripe.rect()
    if stripe_clicked_at ~= nil then send_to_focus_helper("pointer") end
end

local function remove_window_item(window_id)
    window_id = tostring(window_id)
    local window = windows_by_id[window_id]
    if window == nil then
        logger.warning("No opened window found for window item " .. window_id)
        return
    end

    windows_by_id[window_id] = nil
    item_drawing[window_id] = nil
    item_added[window_id] = nil
    sbar.remove(window_item_name(window_id))
    fit.forget(window_item_name(window_id))
    logger.info("Removed window " .. window_id .. " (" .. window.app .. ")")
end

local function add_window_item(window)
    local window_id = tostring(window.id)
    if windows_by_id[window_id] then
        logger.warning("Window " .. window_id .. " already exists")
        return
    end

    local item = sbar.add("item", window_item_name(window_id), {
        display = bar_helper.get_display_id_for_sbar_item(window),
        drawing = false,
        padding_left = 0,
        padding_right = 0,
        icon = {
            string = app_icons[window.app] or app_icons.default,
            font = window_icon_font(window),
            color = window_icon_color(window),
            padding_left = settings.workspace.app_padding,
            padding_right = settings.workspace.app_label_gap
        },
        label = {
            string = window_app_label(window),
            drawing = true,
            font = {
                family = settings.font.text,
                style = settings.font.style_map["Regular"],
                size = settings.workspace.app_label_size
            },
            color = window_icon_color(window),
            padding_left = 0,
            padding_right = settings.workspace.app_padding
        }
    })

    item:subscribe("mouse.clicked", function() focus_window(window_id) end)
    windows_by_id[window_id] = window
    item_drawing[window_id] = false
    items_added = items_added + 1
    item_added[window_id] = items_added
end

local function remove_closed_windows(current_windows)
    local closed_ids = {}
    for window_id in pairs(windows_by_id) do
        if current_windows[window_id] == nil then
            table.insert(closed_ids, window_id)
        end
    end
    for _, window_id in ipairs(closed_ids) do
        remove_window_item(window_id)
    end
end

-- Hammerspoon publishes windows sorted by id, and items keep their insertion
-- order within a display, so appending new ones keeps the strip stable without
-- any --move calls.
local function sync_window_items(current_windows)
    remove_closed_windows(current_windows)

    local current_window_ids = {}
    for window_id in pairs(current_windows) do
        table.insert(current_window_ids, window_id)
    end
    table.sort(current_window_ids, function(a, b) return tonumber(a) < tonumber(b) end)

    local added_items = false
    for _, window_id in ipairs(current_window_ids) do
        local window = current_windows[window_id]
        local existing = windows_by_id[window_id]
        if existing == nil then
            add_window_item(window)
            added_items = true
        else
            windows_by_id[window_id] = window
            if existing.display ~= window.display then
                sbar.set(window_item_name(window_id), {
                    display = bar_helper.get_display_id_for_sbar_item(window)
                })
            end
        end
    end

    -- New window items append to the strip, so the stripe goes back to its end.
    if added_items then stripe.reattach() end

    local focused_item, last_item_name = reconcile_window_items()
    stripe.place(focused_item, last_item_name, focused_display)

    return current_windows
end

-- click_seq is the newest click Hammerspoon had handled when it wrote the
-- list. A list older than the pending click still names the window that was
-- focused before it: its windows are applied, its focus is not, or the stripe
-- would go back and forth. A list written after the click is the truth,
-- whichever window it names: another window may have taken the focus since.
function sync_state(click_seq)
    state_sync_generation = state_sync_generation + 1
    local generation = state_sync_generation

    return windows_helper.query()
        :next(function(current_windows)
            if generation ~= state_sync_generation then return current_windows end

            local stale = pending_click ~= nil and (click_seq or 0) < pending_click.seq
            if not stale then
                pending_click = nil
                focused_app_key, focused_display = nil, nil
                for _, window in pairs(current_windows) do
                    if window.focused then
                        focused_app_key = window_app_key(window)
                        focused_display = window.display
                        break
                    end
                end
            end

            return sync_window_items(current_windows)
        end)
end

local function setup_observers()
    logger.startup("START - LISTENERS_INIT - Setting up event listeners")
    local observer = sbar.add("item", { drawing = false, updates = true })

    -- Hammerspoon fires this after writing its window-state file.
    sbar.add("event", "hs_windows_changed")
    observer:subscribe("hs_windows_changed", function(env)
        return sync_state(tonumber(env.CLICK_SEQ))
            :next(function()
                logger.success("Window state synchronized")
            end, handle_error)
    end)

    sbar.add("event", "strip_focused")
    observer:subscribe("strip_focused", function(env)
        click_focused(tonumber(env.CLICK_SEQ))
    end)

    sbar.add("event", "strip_pointer")
    observer:subscribe("strip_pointer", function(env)
        local live = stripe_clicked_at
        stripe_clicked_at = nil
        if live then stripe_click_at(live, { tonumber(env.X), tonumber(env.SCREEN_X) }) end
    end)
    start_focus_helper()

    -- The widgets change width too (media appearing, longer values): refit
    -- now and then, and move the stripe only if the strip changed.
    observer:set({ update_freq = 5 })
    observer:subscribe("routine", function()
        if pending_click ~= nil then return end
        local focused_item, last_item_name, refitted = reconcile_window_items()
        if refitted then stripe.place(focused_item, last_item_name, focused_display) end
    end)

    -- Arrangement ids move when displays do, and the items sit on them.
    observer:subscribe("display_change", function()
        bar_helper.invalidate()
        fit.invalidate()
        return sync_state():next(nil, handle_error)
    end)

    logger.success("SUCCESS - LISTENERS_INIT - Event listeners set up")
end

local function run()
    logger.startup("START - WINDOWS_INIT - Initializing window items")
    return sync_state()
        :next(function()
            logger.success("SUCCESS - WINDOWS_INIT - Window items initialized")
        end, handle_error)
        :next(setup_observers, handle_error)
end

return { run = run }
