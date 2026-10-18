local icons = require("icons")
local colors = require("colors")
local settings = require("settings")

-- Execute the event provider binary which provides the event "network_update"
-- for the network interface "en0", which is fired every 2.0 seconds.
sbar.exec(
    "killall network_load >/dev/null; ~/.config/sketchybar/helpers/event_providers/network_load/bin/network_load en0 network_update 2.0")

local popup_width = 250
local graph_width = 66
local graph_peak_decay = 0.92
-- ponytail: exponential moving average; raise toward 1 for a snappier graph, lower for smoother
local graph_smoothing = 0.4
local upload_peak = 1
local download_peak = 1
local upload_smoothed = 0
local download_smoothed = 0

local function format_rate(bytes_per_second)
    local units = { "B/s", "kB/s", "MB/s", "GB/s" }
    local value = math.max(0, bytes_per_second or 0)
    local unit = 1

    while value >= 1000 and unit < #units do
        value = value / 1000
        unit = unit + 1
    end

    if value >= 100 or unit == 1 then
        return string.format("%.0f %s", value, units[unit])
    end
    return string.format("%.1f %s", value, units[unit])
end

local function graph_value(rate, peak, smoothed)
    peak = math.max(rate, peak * graph_peak_decay, 1)
    local value = math.min(rate / peak, 1)
    return smoothed + graph_smoothing * (value - smoothed), peak
end

-- The graph sits behind its rate label, so it stays dim: a faint fill with
-- a thin line on top.
local function graph_colors(color)
    return {
        color = colors.with_alpha(color, 0.55),
        fill_color = colors.with_alpha(color, 0.14)
    }
end

local function network_graph(name, icon)
    local graph = graph_colors(colors.status.idle)
    graph.line_width = 1.0
    return sbar.add("graph", name, graph_width, {
        position = "right",
        graph = graph,
        background = {
            height = 22,
            color = { alpha = 0 },
            border_color = { alpha = 0 },
            drawing = true
        },
        icon = {
            padding_right = 2,
            font = {
                style = settings.font.style_map["Bold"],
                size = 11.0
            },
            string = icon
        },
        label = {
            string = "0 B/s",
            color = colors.status.muted,
            font = {
                family = settings.font.numbers,
                style = settings.font.style_map["Bold"],
                size = 11.0
            },
            align = "right",
            padding_right = 0,
            width = 0
        },
        padding_left = 2,
        padding_right = 7
    })
end

local wifi_up = network_graph("widgets.wifi1", icons.wifi.upload)
local wifi_down = network_graph("widgets.wifi2", icons.wifi.download)

local wifi = sbar.add("item", "widgets.wifi.padding", {
    position = "right",
    label = {
        drawing = false
    }
})

-- Background around the item
local wifi_bracket = sbar.add("bracket", "widgets.wifi.bracket", { wifi.name, wifi_up.name, wifi_down.name }, {
    background = {
        drawing = false,
        border_width = 0
    },
    popup = {
        align = "center",
        height = 30
    }
})

local ssid = sbar.add("item", {
    position = "popup." .. wifi_bracket.name,
    icon = {
        font = {
            style = settings.font.style_map["BoQld"]
        },
        string = icons.wifi.router
    },
    width = popup_width,
    align = "center",
    label = {
        font = {
            size = 15,
            style = settings.font.style_map["Bold"]
        },
        max_chars = 18,
        string = "????????????"
    },
    background = {
        height = 2,
        color = colors.grey,
        y_offset = -15
    }
})

local hostname = sbar.add("item", {
    position = "popup." .. wifi_bracket.name,
    icon = {
        align = "left",
        string = "Hostname:",
        width = popup_width / 2
    },
    label = {
        max_chars = 20,
        string = "????????????",
        width = popup_width / 2,
        align = "right"
    }
})

local ip = sbar.add("item", {
    position = "popup." .. wifi_bracket.name,
    icon = {
        align = "left",
        string = "IP:",
        width = popup_width / 2
    },
    label = {
        string = "???.???.???.???",
        width = popup_width / 2,
        align = "right"
    }
})

local mask = sbar.add("item", {
    position = "popup." .. wifi_bracket.name,
    icon = {
        align = "left",
        string = "Subnet mask:",
        width = popup_width / 2
    },
    label = {
        string = "???.???.???.???",
        width = popup_width / 2,
        align = "right"
    }
})

local router = sbar.add("item", {
    position = "popup." .. wifi_bracket.name,
    icon = {
        align = "left",
        string = "Router:",
        width = popup_width / 2
    },
    label = {
        string = "???.???.???.???",
        width = popup_width / 2,
        align = "right"
    }
})

sbar.add("item", {
    position = "right",
    width = settings.group_paddings
})

wifi_up:subscribe("network_update", function(env)
    local upload = tonumber(env.upload_bps) or 0
    local download = tonumber(env.download_bps) or 0
    upload_smoothed, upload_peak = graph_value(upload, upload_peak, upload_smoothed)
    download_smoothed, download_peak = graph_value(download, download_peak, download_smoothed)

    wifi_up:push({ upload_smoothed })
    wifi_down:push({ download_smoothed })

    local up_color = upload < 1 and colors.status.idle or colors.status.muted
    local down_color = download < 1 and colors.status.idle or colors.status.muted
    wifi_up:set({
        graph = graph_colors(up_color),
        icon = { color = up_color },
        label = {
            string = format_rate(upload),
            color = upload < 1 and colors.status.muted or colors.status.text
        }
    })
    wifi_down:set({
        graph = graph_colors(down_color),
        icon = { color = down_color },
        label = {
            string = format_rate(download),
            color = download < 1 and colors.status.muted or colors.status.text
        }
    })
end)

wifi:subscribe({ "wifi_change", "system_woke" }, function(env)
    sbar.exec("ipconfig getifaddr en0", function(ip)
        local connected = not (ip == "")
        wifi:set({
            icon = {
                string = connected and icons.wifi.connected or icons.wifi.disconnected,
                color = connected and colors.status.muted or colors.status.alert
            }
        })
    end)
end)

local function hide_details()
    wifi_bracket:set({
        popup = {
            drawing = false
        }
    })
end

local function toggle_details()
    local should_draw = wifi_bracket:query().popup.drawing == "off"
    if should_draw then
        wifi_bracket:set({
            popup = {
                drawing = true
            }
        })
        sbar.exec("networksetup -getcomputername", function(result)
            hostname:set({
                label = result
            })
        end)
        sbar.exec("ipconfig getifaddr en0", function(result)
            ip:set({
                label = result
            })
        end)
        sbar.exec("ipconfig getsummary en0 | awk -F ' SSID : '  '/ SSID : / {print $2}'", function(result)
            ssid:set({
                label = result
            })
        end)
        sbar.exec("networksetup -getinfo Wi-Fi | awk -F 'Subnet mask: ' '/^Subnet mask: / {print $2}'", function(result)
            mask:set({
                label = result
            })
        end)
        sbar.exec("networksetup -getinfo Wi-Fi | awk -F 'Router: ' '/^Router: / {print $2}'", function(result)
            router:set({
                label = result
            })
        end)
    else
        hide_details()
    end
end

wifi_up:subscribe("mouse.clicked", toggle_details)
wifi_down:subscribe("mouse.clicked", toggle_details)
wifi:subscribe("mouse.clicked", toggle_details)
wifi:subscribe("mouse.exited.global", hide_details)

local function copy_label_to_clipboard(env)
    if not env.NAME or env.NAME == "" then
        return
    end
    local label = sbar.query(env.NAME).label.value
    sbar.exec("echo \"" .. label .. "\" | pbcopy")
    sbar.set(env.NAME, {
        label = {
            string = icons.clipboard,
            align = "center"
        }
    })
    sbar.delay(1, function()
        sbar.set(env.NAME, {
            label = {
                string = label,
                align = "right"
            }
        })
    end)
end

ssid:subscribe("mouse.clicked", copy_label_to_clipboard)
hostname:subscribe("mouse.clicked", copy_label_to_clipboard)
ip:subscribe("mouse.clicked", copy_label_to_clipboard)
mask:subscribe("mouse.clicked", copy_label_to_clipboard)
router:subscribe("mouse.clicked", copy_label_to_clipboard)
