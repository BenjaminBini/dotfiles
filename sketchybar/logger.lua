--[[
Enhanced Logger for SketchyBar
Provides color-coded logging functionality completely separate from profiling.
]] --- Enhanced logger module with color coding
-- @module logger
local logger = {}

local settings = require("settings")
local config = settings.logger

local ansi = {
    STANDARD = "\27[37m",      -- Light gray
    CONFIG = "\27[36m",        -- Cyan
    STARTUP = "\27[38;5;214m", -- Orange
    ERROR = "\27[91m",         -- Bright red
    WARNING = "\27[93m",       -- Bright yellow
    SUCCESS = "\27[32m",       -- Green
    INFO = "\27[94m",          -- Blue
    DEBUG = "\27[90m",         -- Dark gray
    TRACE = "\27[2m\27[90m",   -- Dim dark gray
    RESET = "\27[0m",
    BOLD = "\27[1m",
    DIM = "\27[2m"
}

-- Both switches are read once: neither changes while the bar runs, and the
-- window strip logs on every window event.
local use_color = os.getenv("NO_COLOR") ~= "1"

-- sketchybarrc sets SKETCHYBAR_DEBUG as a Lua global; the environment variable
-- of the same name works too. Logging stays on unless one of them is 0 or false.
local function debug_enabled()
    local value = rawget(_G, "SKETCHYBAR_DEBUG")
    if value == nil then value = os.getenv("SKETCHYBAR_DEBUG") end
    value = tostring(value)
    return value ~= "0" and value ~= "false"
end
local enabled = debug_enabled()

local function colorize(color, text, bold)
    if not use_color then return text end
    return (bold and (ansi.BOLD .. color) or color) .. text .. ansi.RESET
end

-- File name and function name of one stack frame.
local function describe_frame(info)
    local source = info.source or "unknown"
    if source:sub(1, 1) == "@" then source = source:sub(2) end

    local filename = source:match("^=%((.+)%)$")
        or source:match("/([^/]+)$") or source:match("([^/]+)$") or source

    local method = info.name
        or (info.what == "main" and "main")
        or (info.what == "C" and "C")
        or "anonymous"
    return filename, method
end

local FRAMEWORK_METHODS = { pcall = true, nonpromisecb = true, promise = true, fire = true, finish = true }

-- Level 4 is the caller of the public logging function: this function, then
-- log_message, then logger.<level>, then the caller.
local CALLER_LEVEL = 4

-- Where the log call was made. With show_all_levels the method also carries
-- the frames above the caller, one per line.
local function get_call_site_info(trace_levels, show_all_levels)
    trace_levels = trace_levels or 0
    local result = { filename = "unknown", line = 0, method = "unknown" }

    if not show_all_levels then
        local info = debug.getinfo(CALLER_LEVEL + trace_levels, "Snl")
        if info then
            result.filename, result.method = describe_frame(info)
            result.line = info.currentline or 0
        end
        return result
    end

    local call_chain = {}
    for level = CALLER_LEVEL, CALLER_LEVEL + trace_levels do
        local info = debug.getinfo(level, "Snl")
        if not info then break end

        local filename, method = describe_frame(info)
        local line = info.currentline or 0
        if level == CALLER_LEVEL then
            result.filename, result.line, result.method = filename, line, method
        end

        -- The promise library's own frames repeat on every chain; keep the
        -- first few for context and drop the rest.
        local is_framework_noise = (filename == "deferred.lua" and FRAMEWORK_METHODS[method])
            or (filename == "=[C]" and method == "pcall")
        if filename == "spaces.lua" or not is_framework_noise
            or level == CALLER_LEVEL or #call_chain < 3 then
            table.insert(call_chain, string.format("[%s:%d@%s]", filename, line, method))
        end
    end

    if #call_chain > 1 then
        local lines = { result.method }
        for i = 2, #call_chain do
            table.insert(lines, "  " .. string.rep("  ", i - 2) .. "└─ " .. call_chain[i])
        end
        result.method = table.concat(lines, "\n")
    end
    return result
end

local function log_message(message, paint, icon, trace_levels, show_all_levels)
    if not enabled then return end

    local call_info = get_call_site_info(trace_levels, show_all_levels)
    local timestamp = os.date("[%H:%M:%S]")

    -- A multi-line method is the caller followed by its call stack.
    local lines = {}
    for line in call_info.method:gmatch("[^\n]+") do
        table.insert(lines, line)
    end
    local method_name = lines[1] or "unknown"
    local call_stack = ""
    if #lines > 1 then
        local padding = string.rep(" ", #timestamp + 1)
        local stack_lines = {}
        for i = 2, #lines do
            table.insert(stack_lines, padding .. lines[i])
        end
        call_stack = "\n" .. table.concat(stack_lines, "\n")
    end

    if #method_name > 25 then
        method_name = method_name:sub(1, 22) .. "..."
    end

    local location = string.format("[%s:%d@%s]", call_info.filename, call_info.line, method_name)
    local padded_location = string.format("%-" .. config.location_width .. "s", location)
    print(icon .. " " .. paint(timestamp .. " " .. padded_location .. " " .. message) .. paint(call_stack))
end

local LEVELS = {
    standard = { color = ansi.STANDARD, icon = "➡️" },
    config = { color = ansi.CONFIG, icon = "⚙️" },
    startup = { color = ansi.STARTUP, bold = true, icon = "🚀" },
    success = { color = ansi.SUCCESS, bold = true, icon = "✅" },
    error = { color = ansi.ERROR, bold = true, icon = "❌" },
    warning = { color = ansi.WARNING, icon = "⚠️" },
    info = { color = ansi.INFO, icon = "ℹ️" },
    debug = { color = ansi.DEBUG, icon = "🐛" },
    dim = { color = ansi.DIM, icon = "💭" },
    trace = { color = ansi.TRACE, icon = "🔍" }
}

-- logger.<level>(message, trace_levels, show_all_levels) prints a line;
-- logger.colors.<level>(text) only colors a string.
logger.colors = {}
for name, level in pairs(LEVELS) do
    local function paint(text)
        return colorize(level.color, text, level.bold)
    end
    logger.colors[name] = paint
    logger[name] = function(message, trace_levels, show_all_levels)
        log_message(message, paint, level.icon, trace_levels, show_all_levels)
    end
end

local function get_stack_trace(skip_levels)
    local stack = {}
    local level = 2 + (skip_levels or 0) -- skip this function and its caller

    -- Capped at 20 frames to keep a runaway recursion readable.
    while level <= 20 do
        local info = debug.getinfo(level, "Snl")
        if not info then break end

        local filename = describe_frame(info)
        local name = info.name or (info.what == "main" and "main" or "anonymous")
        table.insert(stack, string.format("  %d. %s:%d in %s()", level - 1, filename, info.currentline or 0, name))
        level = level + 1
    end

    return table.concat(stack, "\n")
end

logger.error_with_stack = function(message)
    if not enabled then return end
    local stack_trace = get_stack_trace(1)
    log_message(message .. "\nStack trace:\n" .. stack_trace, logger.colors.error, "💥")
end

return logger
