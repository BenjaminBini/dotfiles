local settings = require("settings")
local meter = require("items.widgets.meter")

local WARN, ALERT = 40, 20

local level = meter.level("widgets.battery.level", 28)
local battery = meter.stack("widgets.battery", "BAT", 34)
battery:set({ update_freq = 180 })

sbar.add("item", "widgets.battery.padding", {
    position = "right",
    width = settings.group_paddings
})

local source_row = meter.row(battery, "power")
local remaining_row = meter.row(battery, "remaining")

local function refresh()
    sbar.exec("pmset -g batt", function(batt_info)
        batt_info = tostring(batt_info)
        local charge = tonumber(batt_info:match("(%d+)%%"))
        local on_ac = batt_info:find("AC Power") ~= nil

        local state = "normal"
        if not on_ac and (not charge or charge <= ALERT) then
            state = "alert"
        elseif not on_ac and charge <= WARN then
            state = "warn"
        end
        local text_color, line_color = meter.palette(state)

        battery:set({
            -- The name says where the power comes from.
            icon = { string = on_ac and "AC" or "BAT" },
            label = { string = charge and (charge .. "%") or "?%", color = text_color }
        })
        level:set({ slider = { percentage = charge or 0, highlight_color = line_color } })

        -- A full battery on the adapter reports 0:00, which is not an estimate.
        local remaining = batt_info:match(" (%d+:%d+) remaining")
        if remaining == "0:00" then remaining = nil end
        source_row:set({ label = { string = on_ac and "adapter" or "battery" } })
        remaining_row:set({ label = { string = remaining and (remaining .. " h") or "no estimate" } })
    end)
end

battery:subscribe({ "routine", "forced", "power_source_change", "system_woke" }, refresh)

meter.popup(battery, { battery, level }, nil, refresh)
