local deferred = require("deferred")
local exec = require("helpers.exec")
local logger = require("logger")

-- Hammerspoon writes this file on every window event and then fires
-- hs_windows_changed. See the "Publish window state to SketchyBar" block in
-- ~/.hammerspoon/init.lua for the producer.
local STATE_PATH = os.getenv("HOME") .. "/.cache/sketchybar-windows.json"

local windows = {}

-- Resolves with { [window_id] = window }. A missing or half-written file means
-- "no windows known yet", which is a valid state at startup, not an error.
function windows.query()
    return exec("cat " .. STATE_PATH .. " 2>/dev/null || echo '[]'")
        :next(function(response)
            if type(response) ~= "table" then
                logger.warning("Unreadable window state at " .. STATE_PATH)
                return deferred.new():resolve({})
            end

            local by_id = {}
            for _, window in pairs(response) do
                if window.id then by_id[tostring(window.id)] = window end
            end
            logger.trace("Read window state: " .. tostring(#response) .. " windows")
            return deferred.new():resolve(by_id)
        end, function(err)
            logger.warning("Failed to read window state: " .. tostring(err))
            return deferred.new():resolve({})
        end)
end

return windows
