local test = dofile((debug.getinfo(1, "S").source:match("^@(.*/)") or "./")
  .. "support/harness.lua")

local cacheCalls = 0
local directCalls = 0

local screen = {
  getUUID = function() return "screen-1" end,
  frame = function() return { x = 0, y = 0, w = 1000, h = 800 } end,
}
local app = { isHidden = function() return false end }
local win = {
  id = function() return 1 end,
  screen = function() return screen end,
  application = function() return app end,
  isStandard = function() return true end,
  isMinimized = function() return false end,
  frame = function() return { x = 0, y = 0, w = 1000, h = 800 } end,
}

test.stubModules({
  dropzones = { set = function() end, hide = function() end },
  recency = {
    visibleWindows = function()
      cacheCalls = cacheCalls + 1
      return { win }
    end,
  },
  windowops = { setFrame = function() end },
})

hs = test.hs({
  settings = {
    get = function(key)
      if key == "wm.monitorLayouts" then return { ["screen-1"] = "maxed" } end
      if key == "wm.slotState" then return { order = { ["screen-1"] = { 1 } } } end
      return {}
    end,
    set = function() end,
  },
  screen = { allScreens = function() return { screen } end },
  mouse = { getCurrentScreen = function() return screen end },
  window = {
    focusedWindow = function() return win end,
    visibleWindows = function()
      directCalls = directCalls + 1
      return { win }
    end,
    filter = {
      new = function() return { subscribe = function() end } end,
    },
  },
})

local wm = test.load("wm.lua")
wm.start()

assert(cacheCalls > 0, "window manager did not read the cached window inventory")
assert(directCalls == 0, "window manager performed a synchronous visible-windows sweep")

print("PASS: window manager uses the cached window inventory")
