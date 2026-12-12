local settings = require("settings")
local meter = require("items.widgets.meter")

-- Execute the event provider binary which provides the event "cpu_update" for
-- the cpu load data, which is fired every 2.0 seconds.
sbar.exec("killall cpu_load >/dev/null; ~/.config/sketchybar/helpers/event_providers/cpu_load/bin/cpu_load cpu_update 2.0")

local WARN, ALERT = 60, 85
local HISTORY = 60 -- samples kept for the peak: two minutes at one every 2s
local TOP_PROCESSES = 3

-- Right-positioned items are placed from the right edge inward, so the graph
-- is added before the value that sits on its left.
local graph = meter.graph("widgets.cpu", 56, 22)
local value = meter.stack("widgets.cpu.value", "CPU", 30)

sbar.add("item", "widgets.cpu.padding", {
    position = "right",
    width = settings.group_paddings
})

local history = meter.graph("widgets.cpu.history", meter.popup_width, 48, {
    position = "popup." .. value.name,
    padding_right = 0
})
local user_row = meter.row(value, "user")
local system_row = meter.row(value, "system")
local peak_row = meter.row(value, "peak, 2 min")
local process_rows = {}
for i = 1, TOP_PROCESSES do
    process_rows[i] = meter.row(value, "…")
end

-- `ps` reports each process against one core, so a busy one can pass 100%.
local function refresh_processes()
    sbar.exec("ps -Aceo pcpu,comm -r | head -" .. (TOP_PROCESSES + 1), function(out)
        local i = 0
        for line in tostring(out):gmatch("[^\n]+") do
            local share, name = line:match("^%s*([%d%.,]+)%s+(.+)$")
            share = share and tonumber((share:gsub(",", ".")))
            if share and i < TOP_PROCESSES then
                i = i + 1
                process_rows[i]:set({
                    icon = { string = name },
                    label = { string = string.format("%.0f%%", share) }
                })
            end
        end
    end)
end

local is_open = meter.popup(value, { value, graph }, "open -a 'Activity Monitor'", refresh_processes)

local samples = {}
local shown_level = nil

-- The provider pads its numbers ("03"); show them plain.
local function percent(text)
    local number = tonumber(text)
    return number and string.format("%d%%", number) or "?%"
end

local function level_of(load)
    if load >= ALERT then return "alert" end
    if load >= WARN then return "warn" end
    return "normal"
end

value:subscribe("cpu_update", function(env)
    local load = tonumber(env.total_load)
    if not load or load < 0 or load > 100 then return end

    graph:push({ load / 100 })
    history:push({ load / 100 })
    value:set({ label = { string = string.format("%d%%", load) } })

    -- Colors change far less often than the reading does.
    local level = level_of(load)
    if level ~= shown_level then
        shown_level = level
        local text_color, line_color = meter.palette(level)
        value:set({ label = { color = text_color } })
        graph:set({ graph = meter.graph_colors(line_color) })
        history:set({ graph = meter.graph_colors(line_color) })
    end

    samples[#samples + 1] = load
    if #samples > HISTORY then table.remove(samples, 1) end

    if is_open() then
        local peak = 0
        for _, sample in ipairs(samples) do peak = math.max(peak, sample) end
        user_row:set({ label = { string = percent(env.user_load) } })
        system_row:set({ label = { string = percent(env.sys_load) } })
        peak_row:set({ label = { string = string.format("%d%%", peak) } })
        refresh_processes()
    end
end)
