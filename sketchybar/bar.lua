local settings = require("settings")

-- Equivalent to the --bar domain
sbar.bar({
    topmost = "window",
    height = settings.bar.height,
    color = settings.bar.background,
    padding_right = settings.bar.padding.right,
    padding_left = settings.bar.padding.left,
    -- padding_top = settings.bar.padding.y,
    -- padding_bottom = settings.bar.padding.y,
    sticky = true,
    position = "bottom",
    shadow = false,
    margin = 0,
    y_offset = 0,
    corner_radius = 0,
    border_width = settings.bar.border_width,
    border_color = settings.bar.border,
    blur_radius = 0
})
