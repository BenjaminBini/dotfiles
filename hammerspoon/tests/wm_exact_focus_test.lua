local test = dofile((debug.getinfo(1, "S").source:match("^@(.*/)") or "./")
  .. "support/harness.lua")
local focusedCalls = {}

local function screen(id, x)
  return {
    getUUID = function() return id end,
    frame = function() return { x = x, y = 0, w = 1000, h = 800 } end,
  }
end

local firstScreen = screen("screen-1", 0)
local secondScreen = screen("screen-2", 1000)
local currentScreen = firstScreen

local app = {
  bundleID = function() return "test.app" end,
  isHidden = function() return false end,
}

local win = {
  id = function() return 42 end,
  screen = function() return currentScreen end,
  application = function() return app end,
  isStandard = function() return true end,
  isMinimized = function() return false end,
}
app.allWindows = function() return { win } end

test.stubModules({
  layouts = {},
  windowfocus = {
    focus = function(target, opts)
      focusedCalls[#focusedCalls + 1] = { target = target, reason = opts.reason }
    end,
  },
  windowops = {
    moveToScreen = function(_, target) currentScreen = target end,
  },
})

hs = test.hs({
  screen = { allScreens = function() return { firstScreen, secondScreen } end },
  mouse = { getCurrentScreen = function() return secondScreen end },
  window = {
    focusedWindow = function() return win end,
    visibleWindows = function() return { win } end,
  },
})

local wm = test.load("wm.lua")

wm.moveToMonitor(2)
assert(currentScreen == secondScreen, "move-to-monitor did not move the window")
assert(#focusedCalls == 1 and focusedCalls[1].target == win,
  "move-to-monitor did not restore the exact target window")
assert(focusedCalls[1].reason == "move-to-monitor",
  "move-to-monitor focus has no diagnostic origin")

currentScreen = firstScreen
focusedCalls = {}
wm.summon()
assert(currentScreen == secondScreen, "summon did not move the window")
assert(#focusedCalls == 1 and focusedCalls[1].target == win,
  "summon did not restore the exact target window")
assert(focusedCalls[1].reason == "summon-app",
  "summon focus has no diagnostic origin")

print("PASS: move and summon restore exact window focus")
