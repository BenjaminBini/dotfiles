local icons = require("icons")
local colors = require("colors")
local settings = require("settings")

-- Execute the event provider binary which provides the event "cpu_update" for
-- the cpu load data, which is fired every 2.0 seconds.
sbar.exec("killall cpu_load >/dev/null; ~/.config/sketchybar/helpers/event_providers/cpu_load/bin/cpu_load cpu_update 2.0")

local cpu = sbar.add("graph", "widgets.cpu", 42, {
    position = "right",
    graph = {
        color = colors.with_alpha(colors.status.muted, 0.7),
        fill_color = colors.with_alpha(colors.status.muted, 0.18),
        line_width = 1.0
    },
    background = {
        height = 22,
        color = {
            alpha = 0
        },
        border_color = {
            alpha = 0
        },
        drawing = true
    },
    icon = {
        string = icons.cpu,
        color = colors.status.muted
    },
    label = {
        string = "??%",
        font = {
            family = settings.font.numbers,
            style = settings.font.style_map["Bold"],
            size = 9.0
        },
        align = "right",
        padding_right = 0,
        width = 0,
        y_offset = 4
    },
    padding_right = settings.paddings + 6
})

cpu:subscribe("cpu_update", function(env)
    -- Also available: env.user_load, env.sys_load
    local load = tonumber(env.total_load)
    if load and load >= 0 and load <= 100 then
        cpu:push({ load / 100. })
    end

    local color = colors.status.muted
    if load and load >= 85 then
        color = colors.status.alert
    elseif load and load >= 60 then
        color = colors.status.warn
    end

    cpu:set({
        graph = {
            color = colors.with_alpha(color, 0.7),
            fill_color = colors.with_alpha(color, 0.18)
        },
        label = {
            string = (env.total_load or "??") .. "%",
            color = color == colors.status.muted and colors.status.text or color
        }
    })
end)

cpu:subscribe("mouse.clicked", function(env)
    sbar.exec("open -a 'Activity Monitor'")
end)

-- Background around the cpu item
sbar.add("bracket", "widgets.cpu.bracket", { cpu.name }, {
    background = {
        drawing = false,
        border_width = 0
    }
})

-- Background around the cpu item
sbar.add("item", "widgets.cpu.padding", {
    position = "right",
    width = settings.group_paddings
})
