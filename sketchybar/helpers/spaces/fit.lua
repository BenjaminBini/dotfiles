-- Keeps the window strip (left) from running under the widgets (right).
--
-- The strip shrinks in steps, per display, until it fits:
--   1. every app shows its name;
--   2. only the focused app shows its name;
--   3. icons only.
-- It grows back the same way when room comes back.
--
-- Widths are worked out rather than measured after each change, so the bar
-- never draws a step it is about to leave: the label font is monospace, so a
-- label is as wide as its characters.
local sbar = require("sketchybar")
local settings = require("settings")

local fit = {}

local MARGIN = 16 -- space kept between the two sides
local CHAR_WIDTH = settings.workspace.app_label_size * 0.6
local GAP = settings.workspace.app_label_gap
local PADDING = settings.workspace.app_padding

local label_on = {}      -- window item name -> whether its label is drawn
local side_items = nil   -- { left = { names }, right = { names } }, window items excluded

local function query(name)
    local ok, item = pcall(sbar.query, name)
    if ok and type(item) == "table" then return item end
end

local function load_side_items()
    side_items = { left = {}, right = {} }
    local bar = query("bar")
    for _, name in ipairs(bar and bar.items or {}) do
        if not name:match("^window%.") and name ~= "focus.stripe" then
            local item = query(name)
            local position = item and item.geometry and item.geometry.position
            -- A bracket spans its members and reports no real side.
            if item and item.type ~= "bracket" and side_items[position] then table.insert(side_items[position], name) end
        end
    end
end

-- Calls fn(display_key, x, width) for each place the item is drawn.
local function each_rect(name, fn)
    local item = query(name)
    if not item or not item.geometry or item.geometry.drawing ~= "on" then return end
    for display, rect in pairs(item.bounding_rects or {}) do
        local width = rect.size[1]
        if width > 0 then fn(display, rect.origin[1], width) end
    end
end

-- What drawing a label adds to an item's width.
local function label_width(label)
    return GAP + (utf8.len(label) or #label) * CHAR_WIDTH
end

local function set_label(name, on)
    if label_on[name] == on then return false end
    label_on[name] = on
    sbar.set(name, {
        label = { drawing = on },
        icon = { padding_right = on and GAP or PADDING }
    })
    return true
end

-- entries: the drawn window items, { name, label }. focused_name: the focused
-- app's item, or nil. Returns whether any label changed.
function fit.apply(entries, focused_name)
    if side_items == nil then load_side_items() end

    local right_start, left_end = {}, {}
    for _, name in ipairs(side_items.right) do
        each_rect(name, function(display, x)
            right_start[display] = math.min(right_start[display] or math.huge, x)
        end)
    end
    local function extend_left(display, x, width)
        left_end[display] = math.max(left_end[display] or -math.huge, x + width)
    end
    for _, name in ipairs(side_items.left) do each_rect(name, extend_left) end

    local by_display = {}
    for _, entry in ipairs(entries) do
        if label_on[entry.name] == nil then label_on[entry.name] = true end
        each_rect(entry.name, function(display, x, width)
            extend_left(display, x, width)
            by_display[display] = by_display[display] or {}
            table.insert(by_display[display], entry)
        end)
    end

    local changed = false
    for display, group in pairs(by_display) do
        -- The strip's end with every label drawn, and what the labels of the
        -- apps that are not focused take of it.
        local full_end, others = left_end[display], 0
        for _, entry in ipairs(group) do
            local width = label_width(entry.label)
            if not label_on[entry.name] then full_end = full_end + width end
            if entry.name ~= focused_name then others = others + width end
        end

        local limit = (right_start[display] or math.huge) - MARGIN
        local show_all = full_end <= limit
        local show_focused = show_all or full_end - others <= limit
        for _, entry in ipairs(group) do
            if set_label(entry.name, show_all or (show_focused and entry.name == focused_name)) then
                changed = true
            end
        end
    end
    return changed
end

function fit.forget(name)
    label_on[name] = nil
end

-- Items may have moved to other displays, or new ones been added.
function fit.invalidate()
    side_items = nil
end

return fit
