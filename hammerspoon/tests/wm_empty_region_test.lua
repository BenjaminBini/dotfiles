local test = dofile((debug.getinfo(1, "S").source:match("^@(.*/)") or "./")
  .. "support/harness.lua")
local capturedZones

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
  frame = function() return { x = 20, y = 20, w = 470, h = 720 } end,
}

test.stubModules({
  dropzones = {
    set = function(_, zones) capturedZones = zones end,
    hide = function() end,
  },
  windowops = { setFrame = function() end },
})

hs = test.hs({
  settings = {
    get = function(key)
      if key == "wm.monitorLayouts" then return { ["screen-1"] = "2-cols" } end
      if key == "wm.slotState" then
        return { order = { ["screen-1"] = { 1 } }, split = { ["screen-1"] = 1 } }
      end
      return {}
    end,
    set = function() end,
  },
  screen = { allScreens = function() return { screen } end },
  mouse = { getCurrentScreen = function() return screen end },
  window = {
    focusedWindow = function() return win end,
    visibleWindows = function() return { win } end,
    filter = { new = function()
      return { subscribe = function() end }
    end },
  },
})

local wm = test.load("wm.lua")
wm.start()

assert(capturedZones and #capturedZones == 1,
  "an empty split region did not produce one drop zone")
assert(capturedZones[1].label == "DROP RIGHT" and capturedZones[1].x > 500,
  "the drop zone did not materialize the empty right region")

print("PASS: empty split regions materialize drop zones")
