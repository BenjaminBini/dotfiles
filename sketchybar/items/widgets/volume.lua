local colors = require("colors")
local icons = require("icons")
local settings = require("settings")
local shell_quote = require("helpers.shell_quote")
local meter = require("items.widgets.meter")

local popup_width = 250

local volume_percent = sbar.add("item", "widgets.volume1", {
    position = "right",
    icon = {
        drawing = false
    },
    label = {
        string = "??%",
        padding_left = -1,
        font = {
            family = settings.font.numbers
        }
    }
})

local volume_icon = sbar.add("item", "widgets.volume2", {
    position = "right",
    padding_right = -1,
    icon = {
        string = icons.volume._100,
        width = 0,
        align = "left",
        color = colors.status.muted,
        font = {
            style = settings.font.style_map["Regular"],
            size = 14.0
        }
    },
    label = {
        color = colors.status.muted,
        width = 25,
        align = "left",
        font = {
            style = settings.font.style_map["Regular"],
            size = 14.0
        }
    }
})

local volume_bracket = sbar.add("bracket", "widgets.volume.bracket", {volume_icon.name, volume_percent.name}, {
    background = {
        drawing = false,
        border_width = 0
    },
    popup = {
        align = "center"
    }
})

sbar.add("item", "widgets.volume.padding", {
    position = "right",
    width = settings.group_paddings
})

local volume_slider = sbar.add("slider", popup_width, {
    position = "popup." .. volume_bracket.name,
    slider = {
        highlight_color = colors.status.text,
        background = {
            height = 4,
            corner_radius = 0,
            color = colors.status.idle
        },
        knob = {
            string = "􀀁",
            drawing = true
        }
    },
    background = {
        color = colors.transparent,
        height = 2,
        y_offset = -20
    },
    click_script = 'osascript -e "set volume output volume $PERCENTAGE"'
})

volume_percent:subscribe("volume_change", function(env)
    local volume = tonumber(env.INFO)
    if not volume then return end
    local icon = icons.volume._0
    if volume > 60 then
        icon = icons.volume._100
    elseif volume > 30 then
        icon = icons.volume._66
    elseif volume > 10 then
        icon = icons.volume._33
    elseif volume > 0 then
        icon = icons.volume._10
    end

    local lead = ""
    if volume < 10 then
        lead = "0"
    end

    volume_icon:set({
        label = icon
    })
    volume_percent:set({
        label = lead .. volume .. "%"
    })
    volume_slider:set({
        slider = {
            percentage = volume
        }
    })
end)

local function volume_collapse_details()
    meter.release(volume_collapse_details)
    local drawing = volume_bracket:query().popup.drawing == "on"
    if not drawing then
        return
    end
    volume_bracket:set({
        popup = {
            drawing = false
        }
    })
    sbar.remove('/volume.device\\.*/')
end

local current_audio_device = "None"
local function volume_toggle_details(env)
    if env.BUTTON == "right" then
        sbar.exec("open /System/Library/PreferencePanes/Sound.prefpane")
        return
    end

    local should_draw = volume_bracket:query().popup.drawing == "off"
    if should_draw then
        -- Closes whichever other popup of the bar is open.
        meter.claim(volume_collapse_details)
        volume_bracket:set({
            popup = {
                drawing = true
            }
        })
        sbar.exec("SwitchAudioSource -t output -c", function(result)
            current_audio_device = result:sub(1, -2)
            sbar.exec("SwitchAudioSource -a -t output", function(available)
                local current = current_audio_device
                local counter = 0

                for device in string.gmatch(available, '[^\r\n]+') do
                    local color = colors.status.muted
                    if current == device then
                        color = colors.status.text
                    end
                    sbar.add("item", "volume.device." .. counter, {
                        position = "popup." .. volume_bracket.name,
                        width = popup_width,
                        align = "center",
                        label = {
                            string = device,
                            color = color
                        },
                        click_script = 'SwitchAudioSource -s ' .. shell_quote(device) ..
                            ' && sketchybar --set /volume.device\\.*/ label.color=' .. colors.status.muted ..
                            ' --set $NAME label.color=' .. colors.status.text

                    })
                    counter = counter + 1
                end
            end)
        end)
    else
        volume_collapse_details()
    end
end

local function volume_scroll(env)
    local delta = env.SCROLL_DELTA
    sbar.exec('osascript -e "set volume output volume (output volume of (get volume settings) + ' .. delta .. ')"')
end

volume_icon:subscribe("mouse.clicked", volume_toggle_details)
volume_icon:subscribe("mouse.scrolled", volume_scroll)
volume_percent:subscribe("mouse.clicked", volume_toggle_details)
volume_percent:subscribe("mouse.exited.global", volume_collapse_details)
volume_percent:subscribe("mouse.scrolled", volume_scroll)
