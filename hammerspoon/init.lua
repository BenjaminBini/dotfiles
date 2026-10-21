-- Window management config; the language is defined in CONTEXT.md.

require("hs.ipc") -- enables the `hs` shell CLI (hs -c 'hs.reload()')

hs.window.animationDuration = 0

hs.hotkey.bind({ "cmd", "ctrl" }, "r", hs.reload)

local appfocus = require("appfocus")
local hyperkey = require("hyperkey")
local hyperhint = require("hyperhint")
local modifierdisplay = require("modifierdisplay")
local recency = require("recency")
local sbwindows = require("sbwindows")
local toast = require("toast")
local windowfocus = require("windowfocus")
local wm = require("wm")
local stallprobe = require("stallprobe")

-- Called by name from SketchyBar's window strip: each entry's click script is
-- `hs -c 'hsFocusWindow(<id>)'`.
function hsFocusWindow(id)
  local win = hs.window.get(tonumber(id))
  if win then windowfocus.focus(win, { reason = "sketchybar-window" }) end
end

local hyper = { "cmd", "alt", "ctrl" }
local hypershift = { "cmd", "alt", "ctrl", "shift" }

-- Every hyper shortcut cancels the app-shortcut hint: a press says the user
-- already knows the letter they want.
local function bind(mods, key, fn)
  hs.hotkey.bind(mods, key, stallprobe.wrap("hotkey " .. table.concat(mods, "+") .. " " .. tostring(key), function()
    hyperhint.cancel()
    fn()
  end))
end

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
  W = "com.microsoft.Word",
  E = "com.microsoft.Excel",
  G = "com.DanPristupov.Fork",
  P = "com.electron.wispr-flow",
  D = "com.microsoft.edgemac",
  Z = "com.apple.systempreferences",
}

-- These are slow to launch, so their shortcut must be held for the launch to
-- happen at all (see launchbar.lua).
local heavyApps = {
  ["com.microsoft.Word"] = true,
  ["com.microsoft.Excel"] = true,
  ["com.microsoft.Outlook"] = true,
  ["com.tinyspeck.slackmacgap"] = true,
}

for key, bundleID in pairs(appKeys) do
  appfocus.bind(hyper, key, bundleID, heavyApps[bundleID])
end
-- Overlay sheets: what each non-app shortcut shows on its key (see hyperhint.lua).
hyperhint.start(appKeys, {
  { key = "1", monitor = "1" },
  { key = "2", monitor = "2" },
  { key = "3", monitor = "3" },
  { key = "J", monitor = "↓" },
  { key = "K", monitor = "↑" },
  { key = "tab", glyph = "⇄" },
  { key = "space", monitor = "pointer" },
  { key = "H", layout = "keyboard" },
  -- Bound in Raycast and BoltAI themselves, not here.
  { key = ",", bundleID = "com.raycast.macos" },
  { key = ";", bundleID = "co.podzim.boltai-mobile-setapp" },
}, {
  { key = "1", glyph = "→▭" },
  { key = "2", glyph = "→▭" },
  { key = "3", glyph = "→▭" },
  { key = "J", glyph = "⇣" },
  { key = "K", glyph = "⇡" },
  { key = "left" }, { key = "right" }, { key = "up" }, { key = "down" },
  { key = "F", glyph = "◇" },
  { key = "D", glyph = "⌗" },
  { key = "space", glyph = "⊘" },
  { key = "5", layout = "maxed" },
  { key = "6", layout = "2-cols" },
  { key = "7", layout = "2-rows" },
  { key = "8", layout = "grid" },
  { key = "9", layout = "stacked" },
  { key = "0", layout = "none" },
  { key = "L", glyph = "↻" },
})

-- AZERTY has no unshifted digits, so digit keys are bound by physical keycode.
local digitKeys = { [1] = 18, [2] = 19, [3] = 20, [5] = 23, [6] = 22, [7] = 26, [8] = 28, [9] = 25, [0] = 29 }

-- Focus
for n = 1, 3 do
  bind(hyper, digitKeys[n], function() wm.focusMonitor(n) end)
  bind(hypershift, digitKeys[n], function() wm.moveToMonitor(n) end)
end
bind(hyper, "J", function() wm.cycleFocus(1, hyper) end)
bind(hyper, "K", function() wm.cycleFocus(-1, hyper) end)
bind(hyper, "tab", function() wm.cycleFocusAll(1, hyper) end)
bind(hypershift, "J", function() wm.cycleApp(1, hypershift) end)
bind(hypershift, "K", function() wm.cycleApp(-1, hypershift) end)

-- Move / arrange
for key, dir in pairs({ left = "west", right = "east", up = "north", down = "south" }) do
  bind(hypershift, key, function() wm.moveDir(dir) end)
end
bind(hypershift, "F", wm.toggleFloat)

-- Monitor layout
bind(hypershift, digitKeys[6], function() wm.setLayout("2-cols") end)
bind(hypershift, digitKeys[7], function() wm.setLayout("2-rows") end)
bind(hypershift, digitKeys[8], function() wm.setLayout("grid") end)
bind(hypershift, digitKeys[9], function() wm.setLayout("stacked") end)
bind(hypershift, digitKeys[5], function() wm.setLayout("maxed") end)
bind(hypershift, digitKeys[0], function() wm.setLayout(nil) end)
bind(hypershift, "L", wm.cycleLayout)

-- App-level
bind(hyper, "space", wm.summon)
bind(hypershift, "space", wm.pushAway)

-- Debug panel
local debugpanel = require("debugpanel")
bind(hypershift, "D", debugpanel.toggle)

-- Cheatsheet
local cheatsheet = require("cheatsheet")
local sections = {
  { title = "Focus", items = {
    { "hyper A/F/S/M/O/T/V/C/X/Q/W/E/G/P/D/Z", "focus app / cycle its windows" },
    { "hyper 1/2/3", "focus monitor" },
    { "hyper J/K", "next / prev window on monitor" },
    { "hyper tab", "cycle all windows" },
  } },
  { title = "Move", items = {
    { "h⇧ 1/2/3", "send window to monitor" },
    { "h⇧ J/K", "next / prev window of current app (minimized included)" },
    { "h⇧ ←/→/↑/↓", "swap window with its neighbour in that direction" },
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
    { "hyper ,", "Raycast" },
    { "hyper ;", "Bolt" },
    { "hyper H", "this cheatsheet" },
    { "h⇧ D", "window state debug panel" },
    { "⌘⌃ R", "reload Hammerspoon" },
  } },
}
bind(hyper, "H", function() cheatsheet.toggle(sections) end)

stallprobe.start()
hyperkey.start()
modifierdisplay.start()
recency.start()
sbwindows.start()
wm.start()

toast.show("Hammerspoon loaded")
