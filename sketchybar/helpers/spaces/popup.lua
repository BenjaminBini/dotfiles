local sbar = require("sketchybar")
local colors = require("colors")
local settings = require("settings")

-- ponytail: fixed pool, raise POPUP_ROW_CAPACITY or add scrolling if a real workflow needs more.
local POPUP_ROW_CAPACITY = 16
local popup_rows = {}
local popup_anchor_item = nil
-- Bumped on every show/hide so a pending sbar.delay callback knows it's stale
-- (sbar.delay has no cancel — same token pattern media.lua uses).
local idle_generation = 0

local function popup_row_name(index)
    return "spaces.popup.row." .. index
end

local function init()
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

local function hide()
    idle_generation = idle_generation + 1
    if popup_anchor_item ~= nil then
        sbar.set(popup_anchor_item, { popup = { drawing = false } })
        popup_anchor_item = nil
    end
end

-- Restart the inactivity timer: hide the popup after popup_idle_timeout seconds
-- unless another show() bumps the generation first.
local function schedule_idle_hide()
    local timeout = settings.workspace.popup_idle_timeout
    if timeout == nil or timeout <= 0 then return end
    idle_generation = idle_generation + 1
    local generation = idle_generation
    sbar.delay(timeout, function()
        if generation == idle_generation then hide() end
    end)
end

-- Given the focused app's ordered window list, the focused window id, and the
-- item name to anchor the popup to, render (or hide) the window-list popup.
local function update_focus_popup(windows, focused_window_id, anchor_item)
    if windows == nil or #windows <= 1 then
        hide()
        return
    end

    if popup_anchor_item ~= nil and popup_anchor_item ~= anchor_item then
        hide()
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
    schedule_idle_hide()
end

-- Recompute and repaint (or hide) the popup for the currently focused app,
-- given the caller's window index and naming helpers. Keeps all app/window
-- filtering here so callers only ever pass in raw state, not derived lists.
local function refresh(windows_by_id, sorted_window_ids, focused_app_key, focused_window_id, window_app_key, window_item_name)
    if focused_app_key == nil then
        hide()
        return
    end

    local windows = {}
    for _, window_id in ipairs(sorted_window_ids()) do
        local window = windows_by_id[window_id]
        if window_app_key(window) == focused_app_key then
            table.insert(windows, window)
        end
    end

    if #windows <= 1 then
        hide()
        return
    end

    local anchor_item = window_item_name(tostring(windows[1]["window-id"]))
    update_focus_popup(windows, focused_window_id, anchor_item)
end

return {
    init = init,
    hide = hide,
    refresh = refresh,
}
