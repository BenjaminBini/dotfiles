-- The windows of an app, one per line, with the current one highlighted.
-- init.luau sets the windowList variable while an app shortcut is held:
-- display ID, bundle ID and current position, then one title per line.
-- It is empty when there is nothing to list.
-- OmniWM's focus ribbon stays at the top of the display.

local renderRibbon = require("@self/ribbon")

local WIDTH = 480
local ROW_HEIGHT = 36
local PADDING = 8
local MARGIN = 16

local function row(bundleId: string, title: string, position: number, isCurrent: boolean)
    return ui.row{
        key = "window-" .. position,
        w = WIDTH - 2 * PADDING,
        h = ROW_HEIGHT,
        pad = 10,
        gap = 10,
        align = "leading",
        radius = 10,
        fill = if isCurrent then "accent" else nil,
        ui.icon{ app = bundleId, w = 20, h = 20, placeholder = "app.dashed" },
        ui.text{
            text = title,
            size = 13,
            color = if isCurrent then "accentForeground" else "#a7a9b2",
            maxWidth = WIDTH - 2 * PADDING - 50,
        },
    }
end

local function panel(island, bundleId: string, current: number, titles: { string })
    local usable = island.usableRect
    local tree = {
        key = "panel",
        w = WIDTH,
        h = #titles * ROW_HEIGHT + 2 * PADDING,
        pad = PADDING,
        align = "bottomTrailing",
        dx = usable.x + usable.w - island.size.w - MARGIN,
        dy = usable.y + usable.h - island.size.h - MARGIN,
        radius = 16,
        fill = "#16171af2",
        border = "#ffffff1f",
        borderWidth = 1,
    }
    for position, title in titles do
        table.insert(tree, row(bundleId, title, position, position == current))
    end
    return ui.column(tree)
end

function render(ctx)
    local ribbon = renderRibbon(ctx)
    local island, list = ctx.data.island, ctx.data.vars.windowList
    if not island or not list or list == "" then return ribbon end

    local lines = string.split(list, "\n")
    local displayId, bundleId, current = lines[1], lines[2], tonumber(lines[3])
    if ctx.data.bar.monitorId ~= "display:" .. displayId then return ribbon end

    local titles = table.move(lines, 4, #lines, 1, {})
    return ui.stack{
        w = island.size.w,
        h = island.size.h,
        ribbon,
        panel(island, bundleId, current, titles),
    }
end
