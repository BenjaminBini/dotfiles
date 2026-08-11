-- Window management config; the language is defined in CONTEXT.md.

require("hs.ipc") -- enables the `hs` shell CLI (hs -c 'hs.reload()')

hs.window.animationDuration = 0

hs.hotkey.bind({ "cmd", "ctrl" }, "r", hs.reload)

local appfocus = require("appfocus")
local recency = require("recency")
local sbwindows = require("sbwindows")
local toast = require("toast")
local windowfocus = require("windowfocus")
local wm = require("wm")

-- Called by name from SketchyBar's window strip: each entry's click script is
-- `hs -c 'hsFocusWindow(<id>)'`.
function hsFocusWindow(id)
  local win = hs.window.get(tonumber(id))
  if win then windowfocus.focus(win) end
end

local hyper = { "cmd", "alt", "ctrl" }
local hypershift = { "cmd", "alt", "ctrl", "shift" }

-- Find a bundle id with: osascript -e 'id of app "Name"'
local appKeys = {
  A = "com.apple.ActivityMonitor",
  F = "org.mozilla.nightly",
  S = "com.spotify.client",
  M = "com.tinyspeck.slackmacgap",
  O = "com.microsoft.Outlook",
  T = "com.googlecode.iterm2",
  V = "com.microsoft.VSCode",
  C = "com.anthropic.claudefordesktop",
  X = "com.openai.codex",
  Q = "com.jinghaoshe.qspace.pro",
}

for key, bundleID in pairs(appKeys) do
  appfocus.bind(hyper, key, bundleID)
end

-- AZERTY has no unshifted digits, so digit keys are bound by physical keycode.
local digitKeys = { [1] = 18, [2] = 19, [3] = 20, [5] = 23, [6] = 22, [7] = 26, [8] = 28, [9] = 25, [0] = 29 }

-- Focus
for n = 1, 3 do
  hs.hotkey.bind(hyper, digitKeys[n], function() wm.focusMonitor(n) end)
  hs.hotkey.bind(hypershift, digitKeys[n], function() wm.moveToMonitor(n) end)
end
hs.hotkey.bind(hyper, "J", function() wm.cycleFocus(1, hyper) end)
hs.hotkey.bind(hyper, "K", function() wm.cycleFocus(-1, hyper) end)
hs.hotkey.bind(hyper, "tab", function() wm.cycleFocusAll(1, hyper) end)

-- Move / arrange
hs.hotkey.bind(hypershift, "J", function() wm.moveSlot(1) end)
hs.hotkey.bind(hypershift, "K", function() wm.moveSlot(-1) end)
hs.hotkey.bind(hypershift, "R", wm.rotate)
hs.hotkey.bind(hypershift, "F", wm.toggleFloat)

-- Monitor layout
hs.hotkey.bind(hypershift, digitKeys[6], function() wm.setLayout("2-cols") end)
hs.hotkey.bind(hypershift, digitKeys[7], function() wm.setLayout("2-rows") end)
hs.hotkey.bind(hypershift, digitKeys[8], function() wm.setLayout("grid") end)
hs.hotkey.bind(hypershift, digitKeys[9], function() wm.setLayout("stacked") end)
hs.hotkey.bind(hypershift, digitKeys[5], function() wm.setLayout("maxed") end)
hs.hotkey.bind(hypershift, digitKeys[0], function() wm.setLayout(nil) end)
hs.hotkey.bind(hypershift, "L", wm.cycleLayout)

-- App-level
hs.hotkey.bind(hyper, "space", wm.summon)
hs.hotkey.bind(hypershift, "space", wm.pushAway)

-- Debug panel
local debugpanel = require("debugpanel")
hs.hotkey.bind(hyper, "D", debugpanel.toggle)

-- Cheatsheet
local cheatsheet = require("cheatsheet")
local sections = {
  { title = "Focus", items = {
    { "hyper A/F/S/M/O/T/V/C/X/Q", "focus app / cycle its windows" },
    { "hyper 1/2/3", "focus monitor" },
    { "hyper J/K", "next / prev window on monitor" },
    { "hyper tab", "cycle all windows" },
  } },
  { title = "Move", items = {
    { "h⇧ 1/2/3", "send window to monitor" },
    { "h⇧ J/K", "move window to next / prev slot" },
    { "h⇧ R", "rotate windows one slot" },
    { "h⇧ F", "toggle floating" },
  } },
  { title = "Monitor layout", items = {
    { "h⇧ 6/7/8/9/5", "2-cols / 2-rows / grid / stacked / maxed" },
    { "h⇧ 0", "none (free-form)" },
    { "h⇧ L", "cycle layouts" },
  } },
  { title = "App-level", items = {
    { "hyper space", "summon app to mouse monitor" },
    { "h⇧ space", "push other apps to next monitor" },
  } },
  { title = "Misc", items = {
    { "hyper H", "this cheatsheet" },
    { "hyper D", "window state debug panel" },
    { "⌘⌃ R", "reload Hammerspoon" },
  } },
}
hs.hotkey.bind(hyper, "H", function() cheatsheet.toggle(sections) end)

recency.start()
sbwindows.start()
wm.start()

toast.show("Hammerspoon loaded")
