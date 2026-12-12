local settings = require("settings")
local meter = require("items.widgets.meter")

local SAMPLE_SECONDS = 60
local WARN, ALERT = 80, 90

-- Disk usage moves too slowly for a history to say anything: a level bar.
local level = meter.level("widgets.disk", 40)
local value = meter.stack("widgets.disk.value", "DSK", 30)
value:set({ update_freq = SAMPLE_SECONDS })

sbar.add("item", "widgets.disk.padding", {
    position = "right",
    width = settings.group_paddings
})

local used_row = meter.row(value, "used")
local free_row = meter.row(value, "free")
local total_row = meter.row(value, "total")

meter.popup(value, { value, level }, "open -a 'Disk Utility'")

value:subscribe({ "routine", "forced", "system_woke" }, function()
    -- The data volume holds everything writable; the read-only system root
    -- reports a capacity that ignores it. Columns: size, used, free, capacity.
    sbar.exec("df -H /System/Volumes/Data | awk 'NR==2{print $2, $3, $4, $5}'", function(out)
        local total, used, free, percent = tostring(out):match("(%S+)%s+(%S+)%s+(%S+)%s+(%d+)%%")
        percent = tonumber(percent)
        if not percent then
            value:set({ label = { string = "?%", color = meter.palette("alert") } })
            return
        end

        local state = percent > ALERT and "alert" or percent > WARN and "warn" or "normal"
        local text_color, line_color = meter.palette(state)
        value:set({ label = { string = percent .. "%", color = text_color } })
        level:set({ slider = { percentage = percent, highlight_color = line_color } })

        used_row:set({ label = { string = used } })
        free_row:set({ label = { string = free } })
        total_row:set({ label = { string = total } })
    end)
end)
