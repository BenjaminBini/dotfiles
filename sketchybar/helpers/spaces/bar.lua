local sbar = require("sketchybar")

-- Hammerspoon reports a window's screen as a CGDirectDisplayID; SketchyBar
-- addresses displays by their arrangement position, so translate between them.
--
-- The display list only changes when a display does, so it is read once and
-- kept: every window sync asks for it, and the query is synchronous.
local arrangement_by_display = nil

local function read_displays()
    local map = {}
    for _, display in pairs(sbar.query("displays")) do
        map[tostring(display["DirectDisplayID"])] = display["arrangement-id"]
    end
    return map
end

-- Call when displays are added, removed or rearranged.
local function invalidate()
    arrangement_by_display = nil
end

local function get_display_id_for_monitor_id(monitor_id)
    if monitor_id == nil or monitor_id == "" then return nil end

    local key = tostring(monitor_id)
    -- An unknown display may simply be newer than the cached list.
    if arrangement_by_display == nil or arrangement_by_display[key] == nil then
        arrangement_by_display = read_displays()
    end
    return arrangement_by_display[key]
end

local function get_display_id_for_sbar_item(window)
    return get_display_id_for_monitor_id(window.display)
end

return {
    get_display_id_for_sbar_item = get_display_id_for_sbar_item,
    invalidate = invalidate,
}
