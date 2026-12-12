local icons = require("icons")
local colors = require("colors")
local settings = require("settings")
local shell_quote = require("helpers.shell_quote")
local meter = require("items.widgets.meter")

-- Execute the event provider binary which provides the event "network_update"
-- for the network interface "en0", which is fired every 2.0 seconds.
sbar.exec(
    "killall network_load >/dev/null; ~/.config/sketchybar/helpers/event_providers/network_load/bin/network_load en0 network_update 2.0")

local popup_width = 250
local graph_width = 56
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

-- Two half-height graphs share one column and one axis, the bar's middle:
-- download rises above it and upload hangs below it. The second graph takes
-- back the first one's width so it lands on the same x.
--
-- A graph can only rise from its bottom edge, so the upload graph is fed the
-- opposite value (1 - rate): its line then starts at the top edge and drops
-- as the rate grows. The fill has to follow: the graph paints below its line
-- in the bar's own color, which leaves the tinted background showing only
-- between the axis and the line.
local function upload_colors(color)
    return {
        graph = {
            color = colors.with_alpha(color, 0.8),
            fill_color = settings.bar.background
        },
        background = { color = colors.with_alpha(color, 0.16) }
    }
end

local RATE_FONT = {
    family = settings.font.numbers,
    style = settings.font.style_map["Semibold"],
    size = 10.0
}

local wifi_down = meter.graph("widgets.net.down", graph_width, 10, { y_offset = 5 })
local wifi_up = meter.graph("widgets.net.up", graph_width, 10, {
    y_offset = -5,
    padding_right = -graph_width
})
wifi_up:set(upload_colors(colors.status.muted))
-- An empty graph holds zeros, which this one would draw as full upload.
local no_upload = {}
for i = 1, graph_width do no_upload[i] = 1 end
wifi_up:push(no_upload)

-- Both rates in one item, stacked the way a meter stacks a name and a value.
local rates = sbar.add("item", "widgets.net.rates", {
    position = "right",
    padding_left = 4,
    padding_right = 6,
    icon = {
        string = "↓ 0 B/s",
        width = 0,
        y_offset = 6,
        color = colors.status.muted,
        padding_left = 0,
        padding_right = 0,
        font = RATE_FONT
    },
    label = {
        string = "↑ 0 B/s",
        width = 74,
        align = "left",
        y_offset = -6,
        color = colors.status.muted,
        padding_left = 0,
        padding_right = 0,
        font = RATE_FONT
    }
})

local wifi = sbar.add("item", "widgets.wifi.padding", {
    position = "right",
    label = {
        drawing = false
    }
})

-- Background around the item
local wifi_bracket = sbar.add("bracket", "widgets.wifi.bracket",
    { wifi.name, rates.name, wifi_up.name, wifi_down.name }, {
        background = meter.open_background,
        popup = {
            align = "center",
            height = 30
        }
    })

-- A background's color turns it on at creation; see meter.popup.
wifi_bracket:set({ background = { drawing = false } })

local ssid = sbar.add("item", {
    position = "popup." .. wifi_bracket.name,
    icon = {
        font = {
            style = settings.font.style_map["Bold"]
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

-- nil until the first sample, so the first one always sets the colors.
local down_active, up_active = nil, nil

rates:subscribe("network_update", function(env)
    local upload = tonumber(env.upload_bps) or 0
    local download = tonumber(env.download_bps) or 0
    upload_smoothed, upload_peak = graph_value(upload, upload_peak, upload_smoothed)
    download_smoothed, download_peak = graph_value(download, download_peak, download_smoothed)

    wifi_up:push({ 1 - upload_smoothed })
    wifi_down:push({ download_smoothed })
    rates:set({
        icon = { string = "↓ " .. format_rate(download) },
        label = { string = "↑ " .. format_rate(upload) }
    })

    -- A direction carrying traffic is bright; an idle one steps back.
    local down_now, up_now = download >= 1, upload >= 1
    if down_now ~= down_active then
        down_active = down_now
        rates:set({ icon = { color = down_now and colors.status.text or colors.status.muted } })
        wifi_down:set({ graph = meter.graph_colors(down_now and colors.status.muted or colors.status.idle) })
    end
    if up_now ~= up_active then
        up_active = up_now
        rates:set({ label = { color = up_now and colors.status.text or colors.status.muted } })
        wifi_up:set(upload_colors(up_now and colors.status.muted or colors.status.idle))
    end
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
    meter.release(hide_details)
    wifi_bracket:set({
        background = { drawing = false },
        popup = {
            drawing = false
        }
    })
end

local function toggle_details()
    local should_draw = wifi_bracket:query().popup.drawing == "off"
    if should_draw then
        meter.claim(hide_details)
        wifi_bracket:set({
            background = { drawing = true },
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
rates:subscribe("mouse.clicked", toggle_details)
wifi:subscribe("mouse.clicked", toggle_details)
wifi:subscribe("mouse.exited.global", hide_details)

local function copy_label_to_clipboard(env)
    if not env.NAME or env.NAME == "" then
        return
    end
    local label = sbar.query(env.NAME).label.value
    sbar.exec("printf '%s\\n' " .. shell_quote(label) .. " | pbcopy")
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
