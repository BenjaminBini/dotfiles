local sbar = require("sketchybar")

-- Hammerspoon reports a window's screen as a CGDirectDisplayID; SketchyBar
-- addresses displays by their arrangement position, so translate between them.
local function get_display_id_for_monitor_id(monitor_id)
    if monitor_id == nil or monitor_id == "" then return nil end
    local displays_items = sbar.query("displays")
    for _, display in pairs(displays_items) do
        if tostring(display["DirectDisplayID"]) == tostring(monitor_id) then
            return display["arrangement-id"]
        end
    end
end

local function get_display_id_for_sbar_item(window)
    return get_display_id_for_monitor_id(window.display)
end

return {
    get_display_id_for_sbar_item = get_display_id_for_sbar_item,
}
