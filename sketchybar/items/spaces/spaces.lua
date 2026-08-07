local sbar = require("sketchybar")
local app_icons = require("helpers.app_icons")
local bar_helper = require("helpers.spaces.bar")
local colors = require("colors")
local logger = require("logger")
local popup = require("helpers.spaces.popup")
local settings = require("settings")
local windows_helper = require("helpers.spaces.windows")

local HS_BIN = "/opt/homebrew/bin/hs"
local MINIMUM_APP_COLOR = colors.app_icon_colors["Spotify"]

local focused_app_key = nil
local focused_window_id = nil
local windows_by_id = {}
local state_sync_generation = 0

local function handle_error(err)
    logger.error("Error: " .. tostring(err))
    return nil
end

local function window_item_name(window_id)
    return "window." .. window_id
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

-- A hairline along the top edge marks the focused app, in the same phosphor
-- green the widgets on the right of the bar use. The item's background is what
-- draws it: shrunk to a couple of pixels and pushed up clear of the label.
local function window_focus_indicator(window)
    return {
        drawing = window_app_key(window) == focused_app_key,
        color = colors.crt.phosphor,
        border_width = 0,
        corner_radius = 0,
        height = settings.workspace.focus_indicator_height,
        y_offset = settings.workspace.focus_indicator_offset,
        padding_left = 0,
        padding_right = 0
    }
end

local function sorted_window_ids()
    local ids = {}
    for id in pairs(windows_by_id) do
        table.insert(ids, id)
    end
    table.sort(ids, function(a, b) return tonumber(a) < tonumber(b) end)
    return ids
end

local function update_focus_popup()
    popup.refresh(windows_by_id, sorted_window_ids, focused_app_key, focused_window_id, window_app_key,
        window_item_name)
end

-- One item represents each app on a display, even when that app has several
-- windows there; the extra windows stay hidden and surface in the popup.
local function reconcile_window_items()
    local seen_apps = {}

    for _, window_id in ipairs(sorted_window_ids()) do
        local window = windows_by_id[window_id]
        local app_key = window_app_key(window)
        local visible = not seen_apps[app_key]
        seen_apps[app_key] = true

        sbar.set(window_item_name(window_id), {
            drawing = visible,
            icon = { color = window_icon_color(window) },
            label = {
                string = window_app_label(window),
                color = window_icon_color(window)
            },
            background = window_focus_indicator(window)
        })
    end

    update_focus_popup()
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

    sbar.add("item", window_item_name(window_id), {
        display = bar_helper.get_display_id_for_sbar_item(window),
        drawing = false,
        click_script = HS_BIN .. " -c 'hsFocusWindow(" .. window_id .. ")'",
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
        },
        background = window_focus_indicator(window)
    })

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

    for _, window_id in ipairs(current_window_ids) do
        local window = current_windows[window_id]
        local existing = windows_by_id[window_id]
        if existing == nil then
            add_window_item(window)
        else
            windows_by_id[window_id] = window
            if existing.display ~= window.display then
                sbar.set(window_item_name(window_id), {
                    display = bar_helper.get_display_id_for_sbar_item(window)
                })
            end
        end
    end

    reconcile_window_items()
    return current_windows
end

local function sync_state()
    state_sync_generation = state_sync_generation + 1
    local generation = state_sync_generation

    return windows_helper.query()
        :next(function(current_windows)
            if generation ~= state_sync_generation then return current_windows end

            focused_app_key = nil
            focused_window_id = nil
            for window_id, window in pairs(current_windows) do
                if window.focused then
                    focused_app_key = window_app_key(window)
                    focused_window_id = window_id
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

    -- Hammerspoon fires this the moment the hyper combo is released, so the
    -- window-list popup disappears as soon as you stop navigating.
    sbar.add("event", "spaces_popup_hide")
    observer:subscribe("spaces_popup_hide", function()
        popup.hide()
    end)

    logger.success("SUCCESS - LISTENERS_INIT - Event listeners set up")
end

local function run()
    logger.startup("START - WINDOWS_INIT - Initializing window items")
    popup.init()
    return sync_state()
        :next(function()
            logger.success("SUCCESS - WINDOWS_INIT - Window items initialized")
        end, handle_error)
        :next(setup_observers, handle_error)
end

return { run = run }
