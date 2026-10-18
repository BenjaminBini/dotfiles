local settings = require("settings")

-- Equivalent to the --bar domain
sbar.bar({
    topmost = "window",
    height = settings.bar.height + settings.bar.border_width,
    color = settings.bar.background,
    padding_right = settings.bar.padding.right,
    padding_left = settings.bar.padding.left,
    -- padding_top = settings.bar.padding.y,
    -- padding_bottom = settings.bar.padding.y,
    sticky = true,
    position = "bottom",
    shadow = false,
    -- ponytail: sketchybar borders all four sides; pushing the bar one
    -- border width past the left, right and bottom screen edges leaves
    -- only the top border visible.
    margin = -settings.bar.border_width,
    y_offset = -settings.bar.border_width,
    corner_radius = 0,
    border_width = settings.bar.border_width,
    border_color = settings.bar.border,
    blur_radius = 0
})
