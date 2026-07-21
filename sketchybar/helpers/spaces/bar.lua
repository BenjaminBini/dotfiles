local sbar = require("sketchybar")
local exec = require("helpers.exec")

local function move_item_after_other_item(item_name, other_item_name)
    return exec("sketchybar --move " .. item_name .. " after " .. other_item_name)
end

local function move_item_before_other_item(item_name, other_item_name)
    return exec("sketchybar --move " .. item_name .. " before " .. other_item_name)
end

local function get_display_id_for_monitor_id(monitor_id)
    local displays_items = sbar.query("displays")
    for _, display in pairs(displays_items) do
        if display["DirectDisplayID"] == monitor_id then
            return display["arrangement-id"]
        end
    end
end

local function get_display_id_for_sbar_item(aerospace_object)
    local monitor_id = aerospace_object["monitor-appkit-nsscreen-screens-id"]
    if monitor_id == nil then
        return nil
    end
    return get_display_id_for_monitor_id(monitor_id)
end

return {
    move_item_after_other_item   = move_item_after_other_item,
    move_item_before_other_item  = move_item_before_other_item,
    get_display_id_for_sbar_item = get_display_id_for_sbar_item,
}
