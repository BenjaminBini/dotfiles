local icons = require("icons")
local colors = require("colors")
local settings = require("settings")

-- One sample a minute: the 42px graph holds the last 42 minutes.
local SAMPLE_SECONDS = 60

local disk = sbar.add("graph", "widgets.disk", 42, {
    position = "right",
    graph = {
        color = colors.with_alpha(colors.status.muted, 0.7),
        fill_color = colors.with_alpha(colors.status.muted, 0.18),
        line_width = 1.0
    },
    background = {
        height = 22,
        color = { alpha = 0 },
        border_color = { alpha = 0 },
        drawing = true
    },
    icon = {
        string = icons.disk,
        color = colors.status.muted,
        font = { family = settings.font.text, size = 16.0 }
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
    update_freq = SAMPLE_SECONDS,
    padding_right = settings.paddings + 6
})

disk:subscribe({ "routine", "forced", "system_woke" }, function()
    -- The data volume holds everything writable; the read-only system root
    -- reports a capacity that ignores it.
    sbar.exec("df -k /System/Volumes/Data | awk 'NR==2{print $5}'", function(out)
        local used = tonumber(out:match("(%d+)%%"))
        if not used then
            disk:set({ label = "?%", icon = { color = colors.status.alert } })
            return
        end

        local color, label_color = colors.status.muted, colors.status.text
        if used > 90 then
            color, label_color = colors.status.alert, colors.status.alert
        elseif used > 80 then
            color, label_color = colors.status.warn, colors.status.warn
        end

        disk:push({ used / 100 })
        disk:set({
            graph = {
                color = colors.with_alpha(color, 0.7),
                fill_color = colors.with_alpha(color, 0.18)
            },
            label = { string = used .. "%", color = label_color },
            icon = { color = color }
        })
    end)
end)

disk:subscribe("mouse.clicked", function()
    sbar.exec("open -a 'Disk Utility'")
end)

sbar.add("item", "widgets.disk.padding", {
    position = "right",
    width = settings.group_paddings
})
