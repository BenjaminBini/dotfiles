-- Window management config; the language is defined in CONTEXT.md.

require("hs.ipc") -- enables the `hs` shell CLI (hs -c 'hs.reload()')

hs.window.animationDuration = 0
-- An app that stops answering accessibility calls (typically just after a
-- wake) blocks the main thread for this long per call. The default is 6s.
hs.window.timeout(0.5)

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

-- A click on SketchyBar's window strip. The strip brings the window's app to
-- the front itself, through its focus_window helper, so a click never waits
-- for this process, then sends "<window id> <seq>" here. This side repeats the
-- focus with the accessibility permission the helper may lack, which settles
-- the key window and its place among the app's windows, and puts the click's
-- number on the next window list.
--
-- A datagram, not `hs -c`: the reply of `hs -c` runs a nested run loop inside
-- its handler, so the calls of quick clicks run inside one another, replies
-- get lost, and each lost reply leaves a wrapper around print.
local STRIP_PORT = 47631
local lastStripClick = 0

-- The server listens on every interface; the strip is on this machine. addr
-- is a sockaddr: length, family, port, then the host bytes.
local function fromThisMachine(addr)
  local family = addr:byte(2)
  if family == 2 then return addr:byte(5) == 127 end
  if family ~= 30 then return false end
  local host = addr:sub(9, 24)
  return host == string.rep("\0", 15) .. "\1"
    or host:sub(1, 13) == string.rep("\0", 10) .. "\255\255\127"
end

-- Clicks that piled up while this process was busy are read one after the
-- other; only the newest is acted on, so the focus does not replay them.
local newestStripClick, stripClickTimer

local finishStripClick = stallprobe.wrap("strip.click", function()
  local click = newestStripClick
  newestStripClick, stripClickTimer = nil, nil
  if not click then return end

  local win = sbwindows.window(click.id)
  if win then windowfocus.focus(win, { reason = "sketchybar-window" }) end
  sbwindows.clicked(click.seq)
end)

stripClicks = hs.socket.udp.server(STRIP_PORT, function(data, addr)
  if not fromThisMachine(addr) then return end
  local id, seq = data:match("^(%d+) (%d+)")
  id, seq = tonumber(id), tonumber(seq)
  -- seq grows with every click; one older than the last seen is dropped.
  if not id or seq < lastStripClick then return end
  lastStripClick = seq

  newestStripClick = { id = id, seq = seq }
  if not stripClickTimer then stripClickTimer = hs.timer.doAfter(0.02, finishStripClick) end
end)
if stripClicks then
  stripClicks:receive()
else
  hs.printf("init: cannot listen on UDP port %d, strip clicks will not settle the key window", STRIP_PORT)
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
  -- Digits, arrows and space are bound in aerospace.toml, not here.
  { key = "0", monitor = "0" },
  { key = "1", monitor = "1" },
  { key = "2", monitor = "2" },
  { key = "3", monitor = "3" },
  { key = "4", monitor = "4" },
  { key = "left" }, { key = "right" }, { key = "up" }, { key = "down" },
  { key = "J", monitor = "↓" },
  { key = "K", monitor = "↑" },
  { key = "tab", glyph = "⇄" },
  { key = "space", layout = "2-cols" },
  { key = "H", layout = "keyboard" },
  -- Bound in Raycast and BoltAI themselves, not here.
  { key = ",", bundleID = "com.raycast.macos" },
  { key = ";", bundleID = "co.podzim.boltai-mobile-setapp" },
}, {
  { key = "0", glyph = "→▭" },
  { key = "1", glyph = "→▭" },
  { key = "2", glyph = "→▭" },
  { key = "3", glyph = "→▭" },
  { key = "4", glyph = "→▭" },
  { key = "J", glyph = "⇣" },
  { key = "K", glyph = "⇡" },
  { key = "left" }, { key = "right" }, { key = "up" }, { key = "down" },
  { key = "space", layout = "2-rows" },
})

-- Focus. AeroSpace owns window layout, workspaces and moves (aerospace.toml), so
-- wm.start(), which enforces wm's own layouts, is deliberately never called.
bind(hyper, "J", function() wm.cycleFocus(1, hyper) end)
bind(hyper, "K", function() wm.cycleFocus(-1, hyper) end)
bind(hyper, "tab", function() wm.cycleFocusAll(1, hyper) end)
bind(hypershift, "J", function() wm.cycleApp(1, hypershift) end)
bind(hypershift, "K", function() wm.cycleApp(-1, hypershift) end)

-- Cheatsheet
local cheatsheet = require("cheatsheet")
local sections = {
  { title = "Focus", items = {
    { "hyper A/F/S/M/O/T/V/C/X/Q/W/E/G/P/D/Z", "focus app / cycle its windows" },
    { "hyper 0-4", "go to workspace" },
    { "hyper F1/F2/F3", "focus monitor" },
    { "hyper ←/→", "prev / next app in workspace" },
    { "hyper ↑/↓", "prev / next window of current app" },
    { "hyper $", "back to last focused window" },
    { "hyper J/K", "next / prev window on monitor" },
    { "hyper tab", "cycle all windows" },
  } },
  { title = "Move", items = {
    { "h⇧ 0-4", "send window to workspace" },
    { "h⇧ F1/F2/F3", "send window to monitor" },
    { "h⇧ A/Z/E", "send workspace to monitor 1/2/3" },
    { "h⇧ J/K", "next / prev window of current app (minimized included)" },
    { "h⇧ ←/→/↑/↓", "move window in that direction" },
  } },
  { title = "Layout", items = {
    { "hyper space", "horizontal tiles / accordion" },
    { "h⇧ space", "vertical tiles / accordion" },
    { "hyper ↩", "toggle floating" },
    { "h⇧ ↩", "fullscreen" },
  } },
  { title = "Misc", items = {
    { "hyper ,", "Raycast" },
    { "hyper ;", "Bolt" },
    { "hyper H", "this cheatsheet" },
    { "h⇧ esc", "reload AeroSpace and SketchyBar" },
    { "⌘⌃ R", "reload Hammerspoon" },
  } },
}
bind(hyper, "H", function() cheatsheet.toggle(sections) end)

stallprobe.start()
require("wakeguard").start()
hyperkey.start()
modifierdisplay.start()
recency.start()
sbwindows.start()

toast.show("Hammerspoon loaded")
