local test = dofile((debug.getinfo(1, "S").source:match("^@(.*/)") or "./")
  .. "support/harness.lua")
local focusedTarget

local function screen(id, x)
  return {
    getUUID = function() return id end,
    frame = function() return { x = x, y = 0, w = 1000, h = 800, center = { x = x + 500, y = 400 } } end,
  }
end

local firstScreen = screen("screen-1", 0)
local secondScreen = screen("screen-2", 1000)

local app = { isHidden = function() return false end }
local function window(id, targetScreen)
  return {
    id = function() return id end,
    screen = function() return targetScreen end,
    application = function() return app end,
    isStandard = function() return true end,
    isMinimized = function() return false end,
  }
end

local current = window(1, firstScreen)
local older = window(2, secondScreen)
local recent = window(3, secondScreen)

test.stubModules({
  layouts = {},
  recency = {
    visibleWindows = function() return { older, recent } end,
    sort = function() return { recent, older } end,
  },
  windowfocus = { focus = function(win) focusedTarget = win end },
})

hs = test.hs({
  settings = {
    get = function(key)
      if key == "wm.slotOrder" then
        return { ["screen-2"] = { recent:id(), older:id() } }
      end
      return {}
    end,
    set = function() end,
  },
  screen = { allScreens = function() return { firstScreen, secondScreen } end },
  mouse = {
    getCurrentScreen = function() return firstScreen end,
    absolutePosition = function() end,
  },
  window = {
    focusedWindow = function() return current end,
    visibleWindows = function() return { current, older, recent } end,
  },
})

local wm = test.load("wm.lua")
wm.focusMonitor(2)

assert(focusedTarget == recent,
  "monitor focus did not preserve the persisted authoritative slot order")

print("PASS: monitor focus uses persisted authoritative slot order")
