local logger = require("logger")
local sbar = require("sketchybar")
local deferred = require("deferred")

-- Promisified sbar.exec: resolves with the result, rejects with the exit code.
local function exec(cmd)
    local d = deferred.new()
    sbar.exec(cmd, function(result, exit_code)
        if exit_code ~= 0 then
            logger.warning("Failed to execute command: " .. cmd .. " (exit code: " .. exit_code .. ")")
            logger.warning("Result: " .. tostring(result))
            return d:reject(exit_code)
        end
        return d:resolve(result)
    end)
    return d
end

return exec
