-- App name -> icon string for sketchybar-app-font.
--
-- The font describes itself: its `meta` table holds an `APPM` data map, JSON
-- of { version, release, icons = { { ligature, codepoint, app_names }, ... } },
-- as its README recommends reading it instead of a copied icon_map.lua. So the
-- icons always match the installed font: update the font, and new apps get
-- their icons with nothing to edit here.
--
-- app_icons["Safari"] gives the glyph's character; app_icons.default the
-- fallback. An app name ending in "*" in the font matches by prefix.
local logger = require("logger")

local FONT_PATH = os.getenv("HOME") .. "/Library/Fonts/sketchybar-app-font.ttf"

-- Icons drawn in helpers/app_font and added to the installed font by
-- add_glyphs.py, while their pull requests upstream wait for a release. They
-- are ligatures, as add_glyphs.py adds no APPM entry. Remove an entry, and its
-- SVG, once a font release has the icon.
local PENDING = {
    ["AlDente"] = ":aldente:",
    ["AlDente Pro"] = ":aldente:",
    ["Shottr"] = ":shottr:",
    ["Taphouse"] = ":taphouse:",
}

-- A JSON reader for the APPM payload: objects, arrays, strings, numbers,
-- true, false and null.
local function decode_json(text)
    local pos = 1

    local function skip()
        pos = text:find("[^ \t\r\n]", pos) or #text + 1
    end

    local function fail(what)
        error(string.format("APPM JSON: %s at byte %d", what, pos))
    end

    local value

    local function string_value()
        local parts = {}
        pos = pos + 1 -- opening quote
        while true do
            local stop = text:find('["\\]', pos)
            if not stop then fail("unterminated string") end
            table.insert(parts, text:sub(pos, stop - 1))
            if text:sub(stop, stop) == '"' then
                pos = stop + 1
                return table.concat(parts)
            end
            local escape = text:sub(stop + 1, stop + 1)
            if escape == "u" then
                local code = tonumber(text:sub(stop + 2, stop + 5), 16)
                pos = stop + 6
                -- A surrogate pair stands for one character outside the BMP.
                if code and code >= 0xD800 and code <= 0xDBFF and text:sub(pos, pos + 1) == "\\u" then
                    local low = tonumber(text:sub(pos + 2, pos + 5), 16)
                    code = 0x10000 + (code - 0xD800) * 0x400 + (low - 0xDC00)
                    pos = pos + 6
                end
                table.insert(parts, utf8.char(code))
            else
                local plain = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }
                table.insert(parts, plain[escape] or escape)
                pos = stop + 2
            end
        end
    end

    local function list(close, item)
        pos = pos + 1
        skip()
        if text:sub(pos, pos) == close then
            pos = pos + 1
            return
        end
        while true do
            item()
            skip()
            local char = text:sub(pos, pos)
            pos = pos + 1
            if char == close then return end
            if char ~= "," then fail("expected , or " .. close) end
        end
    end

    function value()
        skip()
        local char = text:sub(pos, pos)
        if char == "{" then
            local object = {}
            list("}", function()
                skip()
                local key = string_value()
                skip()
                if text:sub(pos, pos) ~= ":" then fail("expected :") end
                pos = pos + 1
                object[key] = value()
            end)
            return object
        elseif char == "[" then
            local array = {}
            list("]", function() table.insert(array, value()) end)
            return array
        elseif char == '"' then
            return string_value()
        end
        for word, result in pairs({ ["true"] = true, ["false"] = false, ["null"] = false }) do
            if text:sub(pos, pos + #word - 1) == word then
                pos = pos + #word
                if word == "null" then return nil end
                return result
            end
        end
        local number = text:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
        if not number or number == "" then fail("unexpected " .. char) end
        pos = pos + #number
        return tonumber(number)
    end

    return value()
end

-- Returns the APPM JSON text from the font file, or nil and a reason.
local function read_appm(path)
    local file = io.open(path, "rb")
    if not file then return nil, "no font at " .. path end
    local data = file:read("a")
    file:close()

    local table_count = string.unpack(">I2", data, 5)
    local meta_offset
    for i = 0, table_count - 1 do
        local record = 13 + i * 16
        if data:sub(record, record + 3) == "meta" then
            meta_offset = string.unpack(">I4", data, record + 8)
        end
    end
    if not meta_offset then return nil, "the font has no meta table" end

    -- meta: version, flags, reserved, data map count, then the data maps
    -- (tag, offset from the table's start, length).
    local map_count = string.unpack(">I4", data, meta_offset + 13)
    for i = 0, map_count - 1 do
        local map = meta_offset + 17 + i * 12
        local tag, offset, length = string.unpack(">c4I4I4", data, map)
        if tag == "APPM" then
            return data:sub(meta_offset + offset + 1, meta_offset + offset + length)
        end
    end
    return nil, "the font has no APPM data map"
end

local exact, prefixes = {}, {}
local default_icon = ":default:"

local ok, err = pcall(function()
    local json, reason = read_appm(FONT_PATH)
    if not json then error(reason) end
    local appm = decode_json(json)
    for _, icon in ipairs(appm.icons) do
        local ligature, codepoint, app_names = icon[1], icon[2], icon[3]
        local glyph = utf8.char(codepoint)
        if ligature == ":default:" then default_icon = glyph end
        for _, name in ipairs(app_names or {}) do
            if name:sub(-1) == "*" then
                table.insert(prefixes, { name:sub(1, -2), glyph })
            else
                exact[name] = glyph
            end
        end
    end
    -- The longest prefix wins.
    table.sort(prefixes, function(a, b) return #a[1] > #b[1] end)
    logger.info(string.format("App icons: %d names from sketchybar-app-font %s", #appm.icons, appm.release))
end)
if not ok then
    logger.error("App icons unavailable, every app gets the default icon: " .. tostring(err))
end

local function lookup(app_name)
    local icon = PENDING[app_name] or exact[app_name]
    if icon then return icon end
    for _, prefix in ipairs(prefixes) do
        if app_name:sub(1, #prefix[1]) == prefix[1] then return prefix[2] end
    end
end

return setmetatable({ default = default_icon }, {
    __index = function(_, app_name)
        if type(app_name) == "string" then return lookup(app_name) end
    end
})
