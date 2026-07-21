local sbar = require("sketchybar")
local aerospace = require("helpers.spaces.aerospace")
local app_icons = require("helpers.app_icons")
local bar_helper = require("helpers.spaces.bar")
local colors = require("colors")
local deferred = require("deferred")
local logger = require("logger")
local settings = require("settings")

local AEROSPACE_BIN = "/opt/homebrew/bin/aerospace"
local VISIBLE_WORKSPACES = { ["0"] = true, ["1"] = true, ["2"] = true, ["3"] = true, ["4"] = true }

local focused_app_key = nil
local focused_window_id = nil
local focused_workspace = nil
local windows_by_id = {}
local workspace_displays = {}
local state_sync_generation = 0
local pending_focused_workspace = nil

-- ponytail: fixed pool, raise POPUP_ROW_CAPACITY or add scrolling if a real workflow needs more.
local POPUP_ROW_CAPACITY = 16
local popup_rows = {}
local popup_anchor_item = nil

local function handle_error(err)
    logger.error("Error: " .. tostring(err))
    return nil
end

local function window_item_name(window_id)
    return "window." .. window_id
end

local function workspace_end_item_name(workspace)
    return "workspace.end." .. workspace
end

local function window_app_key(window)
    return window.workspace .. "/" .. window["app-name"]
end

local function window_icon_color(window)
    local color = colors.app_icon_colors[window["app-name"]] or colors.grey
    if window.workspace == focused_workspace then return color end
    return colors.with_alpha(color, settings.workspace.inactive_window_alpha)
end

local function window_icon_font(window)
    local icon = settings.workspace.app_icon
    return {
        family = icon.family,
        style = icon.style,
        size = icon.optical_sizes[window["app-name"]] or icon.size
    }
end

local function window_app_label(window)
    local app_name = window["app-name"]
    return settings.workspace.app_labels[app_name] or app_name
end

local function workspace_icon_color(workspace)
    if workspace == focused_workspace then return colors.crt.screen end
    return colors.with_alpha(colors.crt.dim, settings.workspace.inactive_alpha)
end

local function workspace_app_background(window)
    local focused = window.workspace == focused_workspace
        and window_app_key(window) == focused_app_key
    return {
        drawing = true,
        color = colors.with_alpha(
            colors.crt.dim,
            focused
                and settings.workspace.focused_window_background_alpha
                or settings.workspace.group_inactive_alpha
        ),
        border_width = 0,
        height = settings.workspace.group_height,
        corner_radius = settings.workspace.group_corner_radius,
        padding_left = 0,
        padding_right = 0
    }
end

local function workspace_number_background(workspace)
    return {
        drawing = true,
        color = workspace == focused_workspace
            and colors.crt.phosphor
            or colors.with_alpha(colors.crt.dim, settings.workspace.group_inactive_alpha),
        border_width = 0,
        height = settings.workspace.group_height,
        corner_radius = settings.workspace.group_corner_radius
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

-- One item represents each app in a workspace, even when that app has several windows.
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
            background = workspace_app_background(window)
        })
    end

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

local function remove_window_item(window_id)
    window_id = tostring(window_id)
    local window = windows_by_id[window_id]
    if window == nil then
        logger.warning("No opened window found for window item " .. window_id)
        return
    end

    local item_name = window_item_name(window_id)
    windows_by_id[window_id] = nil

    sbar.remove(item_name)
    logger.info("Removed window " .. window_id .. " (" .. window["app-name"] .. ")")
end

local function add_window_item(window)
    local window_id = tostring(window["window-id"])
    local workspace = window.workspace
    if not VISIBLE_WORKSPACES[workspace] then return end
    if windows_by_id[window_id] then
        logger.warning("Window " .. window_id .. " already exists")
        return
    end

    local item_name = window_item_name(window_id)
    sbar.add("item", item_name, {
        display = bar_helper.get_display_id_for_sbar_item(window),
        drawing = false,
        click_script = AEROSPACE_BIN .. " focus --window-id " .. window_id,
        padding_left = 0,
        padding_right = 0,
        icon = {
            string = app_icons[window["app-name"]] or app_icons.default,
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
        background = workspace_app_background(window)
    })

    windows_by_id[window_id] = window
    return bar_helper.move_item_before_other_item(item_name, workspace_end_item_name(workspace))
        :next(function()
            sbar.set(item_name, { drawing = true })
            return window
        end)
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

local function sync_window_items(current_windows)
    remove_closed_windows(current_windows)
    local pending_moves = {}

    local current_window_ids = {}
    for window_id in pairs(current_windows) do
        table.insert(current_window_ids, window_id)
    end
    table.sort(current_window_ids, function(a, b) return tonumber(a) < tonumber(b) end)

    for _, window_id in ipairs(current_window_ids) do
        local window = current_windows[window_id]
        local existing = windows_by_id[window_id]
        if existing == nil then
            local move = add_window_item(window)
            if move then table.insert(pending_moves, move) end
        elseif existing.workspace ~= window.workspace then
            windows_by_id[window_id] = window
            sbar.set(window_item_name(window_id), {
                display = bar_helper.get_display_id_for_sbar_item(window)
            })
            local move = bar_helper.move_item_before_other_item(
                window_item_name(window_id),
                workspace_end_item_name(window.workspace)
            )
            if move then table.insert(pending_moves, move) end
        elseif existing["monitor-appkit-nsscreen-screens-id"]
            ~= window["monitor-appkit-nsscreen-screens-id"] then
            windows_by_id[window_id] = window
            sbar.set(window_item_name(window_id), {
                display = bar_helper.get_display_id_for_sbar_item(window)
            })
        else
            windows_by_id[window_id] = window
        end
    end

    return deferred.all(pending_moves):next(function()
        reconcile_window_items()
        return current_windows
    end, function(err)
        handle_error(err)
        reconcile_window_items()
        return current_windows
    end)
end

local function add_workspace_item(workspace_object)
    local workspace = workspace_object.workspace
    local display = bar_helper.get_display_id_for_sbar_item(workspace_object)

    sbar.add("space", workspace, {
        drawing = true,
        display = display,
        click_script = AEROSPACE_BIN .. " workspace " .. workspace,
        icon = {
            drawing = false
        },
        background = workspace_number_background(workspace),
        label = {
            string = workspace,
            drawing = true,
            font = { family = settings.font.text, size = 14 },
            color = workspace_icon_color(workspace),
            width = settings.workspace.number_width,
            align = "center",
            padding_left = 0,
            padding_right = 0
        },
        padding_left = 0,
        padding_right = 0
    })

    local end_item_name = workspace_end_item_name(workspace)
    sbar.add("item", end_item_name, {
        display = display,
        width = settings.workspace.group_margin,
        icon = { drawing = false },
        label = { drawing = false },
        background = { drawing = false },
        padding_left = 0,
        padding_right = 0
    })
    bar_helper.move_item_after_other_item(end_item_name, workspace)

    workspace_displays[workspace] = display
end

local function sync_focused_workspace(workspace)
    if workspace == nil or workspace == focused_workspace then return workspace end
    focused_workspace = workspace
    logger.info("Focused workspace is now " .. workspace)
    reconcile_window_items()
    return workspace
end

local function sync_state(next_focused_workspace)
    if next_focused_workspace ~= nil then
        pending_focused_workspace = next_focused_workspace
    end

    state_sync_generation = state_sync_generation + 1
    local generation = state_sync_generation

    return aerospace.query_all_windows()
        :next(function(windows)
            if generation ~= state_sync_generation then return windows end
            return aerospace.query_focused_window()
                :next(function(window)
                    if generation ~= state_sync_generation then return windows end
                    focused_app_key = window and window_app_key(window) or nil
                    focused_window_id = window and tostring(window["window-id"]) or nil
                    return sync_window_items(windows)
                end)
        end)
        :next(function(windows)
            if generation ~= state_sync_generation then return windows end

            local workspace = pending_focused_workspace
            pending_focused_workspace = nil
            if workspace ~= nil then sync_focused_workspace(workspace) end
            return windows
        end)
end

local function init_workspace_items()
    logger.startup("START - WORKSPACE_INIT - Initializing workspace items")

    return aerospace.query_all_workspaces()
        :next(function(workspaces)
            local visible = {}
            for _, workspace in pairs(workspaces) do
                if VISIBLE_WORKSPACES[workspace.workspace] then
                    table.insert(visible, workspace)
                end
            end
            table.sort(visible, function(a, b) return a.workspace < b.workspace end)

            for _, workspace in ipairs(visible) do
                add_workspace_item(workspace)
            end
        end, handle_error)
        :next(aerospace.query_focused_workspace)
        :next(function(workspace)
            sync_focused_workspace(workspace and workspace.workspace or nil)
            logger.success("SUCCESS - WORKSPACE_INIT - Workspace items initialized")
        end, handle_error)
end

local function init_window_items()
    logger.startup("START - WINDOWS_INIT - Initializing window items")
    return sync_state()
        :next(function()
            logger.success("SUCCESS - WINDOWS_INIT - Window items initialized")
        end, handle_error)
end

local function move_workspace_items(workspace_object)
    local workspace = workspace_object.workspace
    if not VISIBLE_WORKSPACES[workspace] then return end

    local display = bar_helper.get_display_id_for_sbar_item(workspace_object)
    if display == nil then
        logger.warning("Cannot determine display for workspace " .. workspace)
        return
    end
    if display == workspace_displays[workspace] then return end

    sbar.set(workspace, { display = display })
    sbar.set(workspace_end_item_name(workspace), { display = display })
    workspace_displays[workspace] = display
    for window_id, window in pairs(windows_by_id) do
        if window.workspace == workspace then
            sbar.set(window_item_name(window_id), { display = display })
        end
    end
end

local function sync_workspace_displays(workspaces)
    for _, workspace in pairs(workspaces) do
        move_workspace_items(workspace)
    end
    logger.success("Workspace display assignments updated")
end

local function setup_observers()
    logger.startup("START - LISTENERS_INIT - Setting up event listeners")
    local observer = sbar.add("item", { drawing = false, updates = true })

    observer:subscribe("aerospace_workspace_change", function(env)
        return sync_state(env.FOCUSED)
    end)

    observer:subscribe("aerospace_focus_change", function()
        return sync_state()
            :next(function()
                logger.success("Focus change synchronized")
            end, handle_error)
    end)

    observer:subscribe("workspace_changed_monitor", function()
        return aerospace.query_all_workspaces()
            :next(sync_workspace_displays, handle_error)
    end)

    logger.success("SUCCESS - LISTENERS_INIT - Event listeners set up")
end

local function run()
    logger.startup("Starting workspace configuration")
    init_popup_rows()
    return init_workspace_items()
        :next(init_window_items)
        :next(setup_observers, handle_error)
end

return { run = run }
