-- The windows of an app, one per line, with the current one highlighted.
-- init.luau sets the windowList variable while an app shortcut is held:
-- display ID, bundle ID and current position, then one title per line.
-- It is empty when there is nothing to list.
-- The rest of the time, the display shows OmniWM's focus ribbon.

local renderRibbon = require("@self/ribbon")

local WIDTH = 480
local ROW_HEIGHT = 36
local PADDING = 8
local TOP_MARGIN = 24

local function row(bundleId: string, title: string, position: number, isCurrent: boolean)
    return ui.row{
        key = "window-" .. position,
        w = WIDTH - 2 * PADDING,
        h = ROW_HEIGHT,
        pad = 10,
        gap = 10,
        align = "leading",
        radius = 10,
        fill = if isCurrent then "#ffffff26" else nil,
        ui.icon{ app = bundleId, w = 20, h = 20, placeholder = "app.dashed" },
        ui.text{
            text = title,
            size = 13,
            color = if isCurrent then "#ffffff" else "#a7a9b2",
            maxWidth = WIDTH - 2 * PADDING - 50,
        },
    }
end

function render(ctx)
    local island, list = ctx.data.island, ctx.data.vars.windowList
    if not island or not list or list == "" then return renderRibbon(ctx) end

    local lines = string.split(list, "\n")
    local displayId, bundleId, current = lines[1], lines[2], tonumber(lines[3])
    if ctx.data.bar.monitorId ~= "display:" .. displayId then return renderRibbon(ctx) end

    local panel = {
        key = "panel",
        w = WIDTH,
        h = (#lines - 3) * ROW_HEIGHT + 2 * PADDING,
        pad = PADDING,
        dy = island.usableRect.y + TOP_MARGIN,
        radius = 16,
        fill = "#16171af2",
        border = "#ffffff1f",
        borderWidth = 1,
    }
    for index = 4, #lines do
        local position = index - 3
        table.insert(panel, row(bundleId, lines[index], position, position == current))
    end
    return ui.stack{ w = island.size.w, h = island.size.h, align = "top", ui.column(panel) }
end
