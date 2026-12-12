-- Building blocks shared by the monitoring widgets (CPU, disk, network,
-- battery). A widget reads left to right as a name stacked over its value,
-- then a small graph or a level bar; a click opens a popup with the detail.

local colors = require("colors")
local settings = require("settings")

local meter = {}

local POPUP_WIDTH = 220

meter.popup_width = POPUP_WIDTH
-- Behind a widget while its popup is open, to tie the two together.
meter.open_background = {
    drawing = false,
    color = colors.with_alpha(colors.status.muted, 0.16),
    height = settings.bar.height,
    corner_radius = 0,
    border_width = 0
}
-- The unfilled part of a level bar.
meter.track_color = colors.with_alpha(colors.status.idle, 0.35)

-- The colors of a reading: the value text, and the graph or level beside it.
-- Only warnings leave the green.
function meter.palette(level)
    if level == "alert" then return colors.status.alert, colors.status.alert end
    if level == "warn" then return colors.status.warn, colors.status.warn end
    return colors.status.text, colors.status.muted
end

function meter.graph_colors(color)
    return {
        color = colors.with_alpha(color, 0.8),
        fill_color = colors.with_alpha(color, 0.16)
    }
end

-- A name stacked over a value. The name is the icon with no width, so the
-- label starts at the same x and the two offsets put one above the other.
function meter.stack(name, title, value_width)
    return sbar.add("item", name, {
        position = "right",
        padding_left = 6,
        padding_right = 4,
        icon = {
            string = title,
            width = 0,
            y_offset = 7,
            color = colors.status.muted,
            padding_left = 0,
            padding_right = 0,
            font = {
                family = settings.font.text,
                style = settings.font.style_map["Regular"],
                size = 8.0
            }
        },
        label = {
            string = "??%",
            width = value_width,
            align = "left",
            y_offset = -5,
            color = colors.status.text,
            padding_left = 0,
            padding_right = 0,
            font = {
                family = settings.font.numbers,
                style = settings.font.style_map["Bold"],
                size = 12.0
            }
        },
        popup = { align = "center" }
    })
end

-- A history graph with nothing drawn over it. `extra` is merged on top.
function meter.graph(name, width, height, extra)
    local properties = {
        position = "right",
        padding_left = 0,
        padding_right = 6,
        icon = { drawing = false },
        label = { drawing = false },
        graph = meter.graph_colors(colors.status.muted),
        background = {
            height = height,
            color = { alpha = 0 },
            border_color = { alpha = 0 },
            drawing = true
        }
    }
    properties.graph.line_width = 1.0
    for key, value in pairs(extra or {}) do properties[key] = value end
    return sbar.add("graph", name, width, properties)
end

-- A level bar for values that change too slowly to be worth a history.
function meter.level(name, width)
    return sbar.add("slider", name, width, {
        position = "right",
        padding_left = 0,
        padding_right = 6,
        icon = { drawing = false },
        label = { drawing = false },
        slider = {
            percentage = 0,
            highlight_color = colors.status.muted,
            background = {
                height = 4,
                corner_radius = 0,
                color = meter.track_color
            },
            knob = { drawing = false }
        }
    })
end

-- One "title ...... value" line of a widget's popup.
function meter.row(parent, title)
    return sbar.add("item", {
        position = "popup." .. parent.name,
        icon = {
            string = title,
            width = POPUP_WIDTH / 2,
            align = "left",
            color = colors.status.muted,
            max_chars = 18
        },
        label = {
            string = "…",
            width = POPUP_WIDTH / 2,
            align = "right"
        }
    })
end

-- Only one widget's popup is open at a time. A widget claims the slot with
-- the function that closes its own popup when it opens, which first closes
-- whichever popup held the slot, and releases it when it closes.
local close_open_popup = nil

function meter.claim(close)
    local previous = close_open_popup
    close_open_popup = close
    if previous and previous ~= close then previous() end
end

function meter.release(close)
    if close_open_popup == close then close_open_popup = nil end
end

-- Left click toggles the widget's popup, right click runs `open_app`, and
-- leaving the bar closes the popup. `on_open` runs each time it opens.
-- While it is open the whole widget sits on a highlight.
-- Returns a function that tells whether the popup is open.
function meter.popup(anchor, items, open_app, on_open)
    local open = false

    local names = {}
    for i, item in ipairs(items) do names[i] = item.name end
    local highlight = sbar.add("bracket", anchor.name .. ".highlight", names, {
        background = meter.open_background
    })
    -- Giving a background a color turns it on, whatever `drawing` said in
    -- the same call, so it is switched off again once the bracket exists.
    highlight:set({ background = { drawing = false } })

    local set_open
    local function close() set_open(false) end

    function set_open(value)
        if open == value then return end
        open = value
        if value then meter.claim(close) else meter.release(close) end
        anchor:set({ popup = { drawing = value } })
        highlight:set({ background = { drawing = value } })
        if value and on_open then on_open() end
    end

    local function clicked(env)
        if env.BUTTON == "right" then
            if open_app then sbar.exec(open_app) end
            return
        end
        set_open(not open)
    end

    for _, item in ipairs(items) do
        item:subscribe("mouse.clicked", clicked)
    end
    anchor:subscribe("mouse.exited.global", close)

    return function() return open end
end

return meter
