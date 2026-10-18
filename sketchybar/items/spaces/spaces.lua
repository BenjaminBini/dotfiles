local sbar = require("sketchybar")
local app_icons = require("helpers.app_icons")
local bar_helper = require("helpers.spaces.bar")
local colors = require("colors")
local logger = require("logger")
local settings = require("settings")
local stripe = require("helpers.spaces.stripe")
local windows_helper = require("helpers.spaces.windows")

local HS_BIN = "/opt/homebrew/bin/hs"
local MINIMUM_APP_COLOR = colors.app_icon_colors["Spotify"]

local focused_app_key = nil
local focused_display = nil
local windows_by_id = {}
local state_sync_generation = 0

local function handle_error(err)
    logger.error("Error: " .. tostring(err))
    return nil
end

local function window_item_name(window_id)
    return "window." .. window_id
end

local function focus_click_script(window_id)
    return HS_BIN .. " -c 'hsFocusWindow(" .. window_id .. ")'"
end

-- Each display holds a single space, so a window's display is all the grouping
-- there is: one strip entry per app per display.
local function window_app_key(window)
    return tostring(window.display) .. "/" .. window.app
end

local function window_icon_color(window)
    local color = colors.app_icon_colors[window.app] or colors.grey
    return colors.ensure_minimum_contrast(color, MINIMUM_APP_COLOR, colors.crt.screen)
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
    local focused_item, last_focused_display_item = nil, nil

    for _, window_id in ipairs(sorted_window_ids()) do
        local window = windows_by_id[window_id]
        local app_key = window_app_key(window)
        local visible = not seen_apps[app_key]
        seen_apps[app_key] = true

        local item_name = window_item_name(window_id)
        if visible and window.display == focused_display then
            last_focused_display_item = item_name
            if app_key == focused_app_key then
                focused_item = {
                    name = item_name,
                    color = window_icon_color(window),
                    click_script = focus_click_script(window_id)
                }
            end
        end

        sbar.set(item_name, {
            drawing = visible,
            icon = { color = window_icon_color(window) },
            label = {
                string = window_app_label(window),
                color = window_icon_color(window)
            }
        })
    end

    return focused_item, last_focused_display_item
end

-- A click moves the stripe right away instead of waiting for Hammerspoon's
-- state round trip, and asks Hammerspoon for the focus at the same time. The
-- generation bump drops any sync already in flight, which still holds the old
-- focus and would send the stripe back.
local function focus_window(window_id)
    local window = windows_by_id[window_id]
    if window == nil then return end

    sbar.exec(focus_click_script(window_id))
    state_sync_generation = state_sync_generation + 1
    focused_app_key, focused_display = window_app_key(window), window.display
    local focused_item, last_item_name = reconcile_window_items()
    stripe.place(focused_item, last_item_name, focused_display)
end

local function remove_window_item(window_id)
    window_id = tostring(window_id)
    local window = windows_by_id[window_id]
    if window == nil then
        logger.warning("No opened window found for window item " .. window_id)
        return
    end

    windows_by_id[window_id] = nil
    sbar.remove(window_item_name(window_id))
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

local function sync_state()
    state_sync_generation = state_sync_generation + 1
    local generation = state_sync_generation

    return windows_helper.query()
        :next(function(current_windows)
            if generation ~= state_sync_generation then return current_windows end

            focused_app_key, focused_display = nil, nil
            for _, window in pairs(current_windows) do
                if window.focused then
                    focused_app_key = window_app_key(window)
                    focused_display = window.display
                    break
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
    observer:subscribe("hs_windows_changed", function()
        return sync_state()
            :next(function()
                logger.success("Window state synchronized")
            end, handle_error)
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
