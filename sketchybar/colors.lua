local function to0xAARRGGBB(color)
    local hex = color:gsub("#", "")

    if #hex == 6 then
        -- #RRGGBB -> 0xFFRRGGBB (full opacity)
        local result = tonumber("FF" .. hex, 16)
        --  print("result", result)
        return result
    elseif #hex == 8 then
        -- #RRGGBBAA -> 0xAARRGGBB
        local r = hex:sub(1, 2)
        local g = hex:sub(3, 4)
        local b = hex:sub(5, 6)
        local a = hex:sub(7, 8)
        local result = tonumber(a .. r .. g .. b, 16)
        print("result", result)

        return result
    else
        error("Invalid color format: " .. color)
    end
end

local function with_alpha(color, alpha)
    if alpha > 1.0 or alpha < 0.0 then
        return color
    end
    return (color & 0x00ffffff) | (math.floor(alpha * 255.0) << 24)
end

local function srgb_to_linear(channel)
    channel = channel / 255
    if channel <= 0.04045 then return channel / 12.92 end
    return ((channel + 0.055) / 1.055) ^ 2.4
end

local function relative_luminance(color)
    local red = (color >> 16) & 0xff
    local green = (color >> 8) & 0xff
    local blue = color & 0xff
    return 0.2126 * srgb_to_linear(red)
        + 0.7152 * srgb_to_linear(green)
        + 0.0722 * srgb_to_linear(blue)
end

local function contrast_ratio(first, second)
    local lighter = math.max(relative_luminance(first), relative_luminance(second))
    local darker = math.min(relative_luminance(first), relative_luminance(second))
    return (lighter + 0.05) / (darker + 0.05)
end

-- Raise dark colors to a reference contrast without replacing their hue. The
-- binary search finds the smallest sRGB blend toward white that reaches the
-- floor, while preserving the original alpha channel.
local function ensure_minimum_contrast(color, reference, background)
    local minimum = contrast_ratio(reference, background)
    if contrast_ratio(color, background) >= minimum then return color end

    local alpha = color & 0xff000000
    local red = (color >> 16) & 0xff
    local green = (color >> 8) & 0xff
    local blue = color & 0xff
    local low = 0
    local high = 1

    for _ = 1, 16 do
        local blend = (low + high) / 2
        local adjusted = alpha
            | (math.floor(red + (255 - red) * blend + 0.5) << 16)
            | (math.floor(green + (255 - green) * blend + 0.5) << 8)
            | math.floor(blue + (255 - blue) * blend + 0.5)
        if contrast_ratio(adjusted, background) >= minimum then
            high = blend
        else
            low = blend
        end
    end

    return alpha
        | (math.floor(red + (255 - red) * high + 0.5) << 16)
        | (math.floor(green + (255 - green) * high + 0.5) << 8)
        | math.floor(blue + (255 - blue) * high + 0.5)
end

local crt = {
    screen = to0xAARRGGBB("#050905"),
    phosphor = to0xAARRGGBB("#7AFF5C"),
    dim = to0xAARRGGBB("#52AD42"),
    faint = to0xAARRGGBB("#3F7A33"),
    -- Status colors stay in the phosphor family: amber and red CRT tubes.
    amber = to0xAARRGGBB("#FFB547"),
    red = to0xAARRGGBB("#FF5A4F")
}

-- Roles the widgets draw with: values in bright phosphor, icons and graphs
-- dimmer, idle state faint, and only warnings leave the green.
local status = {
    text = crt.phosphor,
    muted = crt.dim,
    idle = crt.faint,
    warn = crt.amber,
    alert = crt.red
}

return {
    bar = {
        bg = 0xd02c2e34,
        border = 0x00000000
    },
    popup = {
        bg = with_alpha(crt.screen, 0.94),
        border = with_alpha(crt.dim, 0.72)
    },
    bg1 = 0xff363944,
    bg2 = 0xff414550,

    rainbow = { 0xFFF64046, 0xFF709D28, 0xFF1982c4, 0xFFEC61AE, 0xFFfa7c2e, 0xFF6a4c93, 0xFFCAA133, 0xFF52a675 },
    to0xAARRGGBB = to0xAARRGGBB,
    apps_colors = {
        ["0"] = to0xAARRGGBB("#8A2BE2"),
        ["1"] = to0xAARRGGBB("#1982C4"),
        ["2"] = to0xAARRGGBB("#FA7C2E"),
        ["3"] = to0xAARRGGBB("#1DB954"),
        ["4"] = to0xAARRGGBB("#CAA133"),
        S = to0xAARRGGBB("#1DB954"),
        F = to0xAARRGGBB("#FF6347"),  -- Tomato red (was T2)
        D = to0xAARRGGBB("#0078d7"),
        T = to0xAARRGGBB("#1E1E1E"),  -- Dark panel
        M = to0xAARRGGBB("#D335D6"),
        V = to0xAARRGGBB("#FF0000"),  -- YouTube red
        AI = to0xAARRGGBB("#8A2BE2"), -- Blue violet (was T3)
        W = to0xAARRGGBB("#DAA520")   -- Goldenrod (was T4)
    },
    apps_focus_font_color = {
        ["0"] = to0xAARRGGBB("#FFFFFF"),
        ["1"] = to0xAARRGGBB("#FFFFFF"),
        ["2"] = to0xAARRGGBB("#FFFFFF"),
        ["3"] = to0xAARRGGBB("#FFFFFF"),
        ["4"] = to0xAARRGGBB("#FFFFFF"),
        S = to0xAARRGGBB("#FFFFFF"),
        F = to0xAARRGGBB("#FFFFFF"),  -- Orange red (was T2)
        D = to0xAARRGGBB("#FFFFFF"),
        T = to0xAARRGGBB("#FFFFFF"),  -- Dark panel
        M = to0xAARRGGBB("#FFFFFF"),
        V = to0xAARRGGBB("#FFFFFF"),  -- YouTube red
        AI = to0xAARRGGBB("#FFFFFF"), -- Dark violet (was T3)
        W = to0xAARRGGBB("#FFFFFF")   -- Gold (was T4)
    },
    app_icon_colors = {
        ["1Password"] = to0xAARRGGBB("#3B66BC"),
        ["Activity Monitor"] = to0xAARRGGBB("#34C759"),
        ["AlDente"] = to0xAARRGGBB("#E6E04A"),
        ["AppCleaner"] = to0xAARRGGBB("#D9A441"),
        ["Arc"] = to0xAARRGGBB("#FC5B5B"),
        ["BetterMouse"] = to0xAARRGGBB("#8FA6C8"),
        ["Brave Browser"] = to0xAARRGGBB("#FB542B"),
        ["ChatGPT"] = to0xAARRGGBB("#10A37F"),
        ["Claude"] = to0xAARRGGBB("#D97757"),
        ["Code"] = to0xAARRGGBB("#23A8F2"),
        ["Code - Insiders"] = to0xAARRGGBB("#24BFA5"),
        ["Cursor"] = to0xAARRGGBB("#E8E8E8"),
        ["Discord"] = to0xAARRGGBB("#5865F2"),
        ["Disk Drill"] = to0xAARRGGBB("#1E90FF"),
        ["Disk Utility"] = to0xAARRGGBB("#AAB2BD"),
        ["Docker"] = to0xAARRGGBB("#2496ED"),
        ["Docker Desktop"] = to0xAARRGGBB("#2496ED"),
        ["Figma"] = to0xAARRGGBB("#F24E1E"),
        ["Finder"] = to0xAARRGGBB("#1E9FEF"),
        ["Firefox"] = to0xAARRGGBB("#FF7139"),
        ["Firefox Developer Edition"] = to0xAARRGGBB("#7B3FF2"),
        ["Firefox Nightly"] = to0xAARRGGBB("#B69CFF"),
        ["Fork"] = to0xAARRGGBB("#14A5D7"),
        ["Ghostty"] = to0xAARRGGBB("#8A6DFF"),
        ["Google Chrome"] = to0xAARRGGBB("#4285F4"),
        ["IntelliJ IDEA"] = to0xAARRGGBB("#FE315D"),
        ["iTerm"] = to0xAARRGGBB("#C7CBD1"),
        ["iTerm2"] = to0xAARRGGBB("#C7CBD1"),
        ["Linear"] = to0xAARRGGBB("#8A8AFF"),
        ["Lunar"] = to0xAARRGGBB("#F8C898"),
        ["Mail"] = to0xAARRGGBB("#1687F8"),
        ["Messages"] = to0xAARRGGBB("#34C759"),
        ["Microsoft Edge"] = to0xAARRGGBB("#0AA0F5"),
        ["Microsoft Excel"] = to0xAARRGGBB("#217346"),
        ["Microsoft OneNote"] = to0xAARRGGBB("#A64FD6"),
        ["Microsoft Outlook"] = to0xAARRGGBB("#0078D4"),
        ["Microsoft PowerPoint"] = to0xAARRGGBB("#D24726"),
        ["Microsoft Teams"] = to0xAARRGGBB("#6264A7"),
        ["Microsoft Word"] = to0xAARRGGBB("#2B579A"),
        ["Molotov"] = to0xAARRGGBB("#F3B909"),
        ["Music"] = to0xAARRGGBB("#FA243C"),
        ["Notes"] = to0xAARRGGBB("#FFD60A"),
        ["Notion"] = to0xAARRGGBB("#F1F1F1"),
        ["Obsidian"] = to0xAARRGGBB("#A88BFA"),
        ["OneDrive"] = to0xAARRGGBB("#0078D4"),
        ["OneNote"] = to0xAARRGGBB("#A64FD6"),
        ["QSpace Pro"] = to0xAARRGGBB("#A465F7"),
        ["Safari"] = to0xAARRGGBB("#0FB5EE"),
        ["Shottr"] = to0xAARRGGBB("#F4511E"),
        ["Slack"] = to0xAARRGGBB("#E01E5A"),
        ["Spotify"] = to0xAARRGGBB("#1DB954"),
        ["Stream Deck"] = to0xAARRGGBB("#C7CBD1"),
        ["System Settings"] = to0xAARRGGBB("#AAB2BD"),
        ["Taphouse"] = to0xAARRGGBB("#F0954A"),
        ["Terminal"] = to0xAARRGGBB("#C7CBD1"),
        ["Wispr Flow"] = to0xAARRGGBB("#C7CBD1"),
        ["XQuartz"] = to0xAARRGGBB("#F28A1E"),
        ["Xcode"] = to0xAARRGGBB("#147EFB"),
        ["Zed"] = to0xAARRGGBB("#E8E8E8")
    },
    crt = crt,
    status = status,
    contrast_ratio = contrast_ratio,
    ensure_minimum_contrast = ensure_minimum_contrast,
    with_alpha = with_alpha,
    white = crt.phosphor,
    dark = to0xAARRGGBB("#222222"),
    grey = crt.faint,
    transparent = 0x00FFFFFF,
    black = crt.screen

}
