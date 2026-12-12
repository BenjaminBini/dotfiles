local colors = require("colors")

return {
    paddings = 3,
    group_paddings = 6,
    bar = {
        height = 36,
        padding = {
            left = 6,
            right = 10,
            y = 0
        },
        background = colors.crt.screen,
        border = colors.with_alpha(colors.crt.dim, 0.72),
        border_width = 1
    },
    items = {
        height = 26,
        corner_radius = 0
    },

    workspace = {
        -- Thickness of the focused app's stripe. Keep it even and at least
        -- bar.border_width: it sits on the bar's top edge and covers the
        -- border there.
        focus_indicator_height = 4,
        -- Frames the stripe takes to travel from the old app to the new one.
        focus_indicator_slide_frames = 14,
        app_padding = 5,
        app_label_gap = 3,
        app_label_size = 11,
        app_labels = {
            ["Firefox Nightly"] = "Nightly",
            ["Activity Monitor"] = "Monitor",
            ["System Settings"] = "Settings",
            ["Karabiner-EventViewer"] = "Karabiner EV",
            ["Karabiner-Elements"] = "Karabiner",
            ["T3 Code (Nightly)"] = "T3 Code",
            ["Google Chrome"] = "Chrome"
        },
        app_icon = {
            family = "sketchybar-app-font",
            style = "Regular",
            size = 15,
            optical_sizes = {
                Claude = 13.5,
                Finder = 14,
                Fork = 14,
                iTerm2 = 14.5
            }
        }
    },

    logger = {
        location_width = 30 -- Minimum width for location info padding
    },

    font = {
        text = "FiraCode Nerd Font Mono",    -- Used for text
        numbers = "FiraCode Nerd Font Mono", -- Used for numbers
        style_map = {
            ["Regular"] = "Regular",
            ["Semibold"] = "Medium",
            ["Bold"] = "SemiBold",
            ["Heavy"] = "Bold",
            ["Black"] = "ExtraBold"
        }
    }
}
