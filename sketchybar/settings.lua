local colors = require("colors")
local icons = require("icons")

return {
    paddings = 3,
    group_paddings = 6,
    modes = {
        main = {
            icon = icons.rebel,
            color = colors.rainbow[1]
        },
        service = {
            icon = icons.nuke,
            color = 0xffff9e64
        }
    },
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
        gap = 5,
        padding = {
            right = 12,
            left = 343,
            top = 0,
            bottom = 0
        },
        default_color = function(workspace)
            return colors.rainbow[workspace + 1]
        end,
        highlight_color = function(workspace)
            return colors.white
        end,
        colors = {
            background = colors.bg1
        },
        corner_radius = 0
    },

    workspace = {
        number_width = 28,
        group_margin = 6,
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
        inactive_alpha = 0.82,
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
