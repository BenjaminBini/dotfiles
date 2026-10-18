local sbar = require("sketchybar")
local bar_helper = require("helpers.spaces.bar")
local exec = require("helpers.exec")
local settings = require("settings")

local SBAR_BIN = "/opt/homebrew/bin/sketchybar"
local ITEM = "focus.stripe"

-- Where the stripe currently sits, so the next focus change knows where its
-- travel starts. nil means the stripe is hidden.
local at_x = nil
local at_display = nil
local at_color = nil
local attached = false

local stripe = {}

-- SketchyBar reports an item's on-screen rect per display, and uses the origin
-- -9999 for the displays the item is absent from. The query fails for an item
-- that closed between two syncs, which is a normal race, not an error.
local function item_rect(item_name)
    if item_name == nil then return nil end

    local ok, item = pcall(sbar.query, item_name)
    if not ok or type(item) ~= "table" or type(item.bounding_rects) ~= "table" then return nil end

    for display, rect in pairs(item.bounding_rects) do
        local origin, size = rect.origin, rect.size
        if type(origin) == "table" and origin[1] and origin[1] > -9999 then
            return { display = display, x = origin[1], width = size and size[1] or 0 }
        end
    end
end

local function hide()
    sbar.set(ITEM, { drawing = false })
    at_x, at_display, at_color = nil, nil, nil
end

-- Puts the stripe item back at the end of the strip. New window items append,
-- and the stripe's background reaches left from wherever the item sits.
function stripe.reattach()
    if attached then sbar.remove(ITEM) end

    local height = settings.workspace.focus_indicator_height
    sbar.add("item", ITEM, {
        drawing = false,
        icon = { drawing = false },
        label = { drawing = false },
        padding_right = 0,
        background = {
            drawing = true,
            border_width = 0,
            corner_radius = 0,
            height = height,
            y_offset = math.floor(settings.bar.height / 2 - height / 2),
            padding_left = 0,
            padding_right = 0
        }
    })
    attached = true
    at_x, at_display, at_color = nil, nil, nil
end

-- Places the stripe over the focused app. When it already marks another app of
-- the same display, it travels there instead of jumping.
--
-- The stripe is its own item, with no icon and no label. SketchyBar animates
-- every property that changes while an item's background moves, so a stripe
-- drawn on an app's own item drags that app's icon and label with it. A blank
-- item has nothing to drag.
--
-- Every item is its own window, and a click lands on the topmost one, so the
-- stripe's window must cover the focused app and nothing else. The item moves
-- by its paddings: padding_left shifts it left from the strip's end onto the
-- app, and padding_right gives the same distance back so it takes no room.
-- It takes the focused app's click script, since it sits over that app.
function stripe.place(focused_item, last_item_name, display)
    if not attached then stripe.reattach() end
    if focused_item == nil or last_item_name == nil then return hide() end

    local target = item_rect(focused_item.name)
    local last = item_rect(last_item_name)
    local sbar_display = bar_helper.get_display_id_for_sbar_item({ display = display })
    if target == nil or last == nil or sbar_display == nil then return hide() end

    local strip_end = last.x + last.width
    local width = math.floor(target.width)
    local to_shift = math.floor(strip_end - target.x)

    local travels = at_x ~= nil and at_display == target.display and at_x ~= target.x
    local from_shift = travels and math.floor(strip_end - at_x) or to_shift
    local from_color = travels and at_color or focused_item.color

    local command = string.format(
        "%s --set %s display=%s drawing=on width=%d padding_left=%d padding_right=%d" ..
        " background.color=0x%08x",
        SBAR_BIN, ITEM, tostring(sbar_display), width, -from_shift, from_shift - width, from_color)

    if travels then
        command = command .. string.format(
            " --animate sin %d --set %s padding_left=%d padding_right=%d background.color=0x%08x",
            settings.workspace.focus_indicator_slide_frames, ITEM, -to_shift, to_shift - width,
            focused_item.color)
    end

    sbar.set(ITEM, { click_script = focused_item.click_script })
    exec(command)
    at_x, at_display, at_color = target.x, target.display, focused_item.color
end

return stripe
