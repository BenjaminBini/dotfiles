-- Wraps a value in single quotes for /bin/sh, so nothing in it is expanded.
-- Labels come from outside (a Wi-Fi network name, an audio device name), and
-- inside double quotes `$(...)` in such a name would run as a command.
local function shell_quote(value)
    return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

return shell_quote
