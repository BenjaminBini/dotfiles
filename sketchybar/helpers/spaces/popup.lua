local sbar = require("sketchybar")
local colors = require("colors")
local settings = require("settings")

-- ponytail: fixed pool, raise POPUP_ROW_CAPACITY or add scrolling if a real workflow needs more.
local POPUP_ROW_CAPACITY = 16
local popup_rows = {}
local popup_anchor_item = nil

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
    if popup_anchor_item ~= nil then
        sbar.set(popup_anchor_item, { popup = { drawing = false } })
        popup_anchor_item = nil
    end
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
end

return {
    init = init,
    hide = hide,
    update_focus_popup = update_focus_popup,
}
