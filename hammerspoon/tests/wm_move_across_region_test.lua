-- Directional move in a split layout: with no neighbour that way, the focused
-- window crosses into the other (empty) region, next to the boundary.
local test = dofile((debug.getinfo(1, "S").source:match("^@(.*/)") or "./")
  .. "support/harness.lua")

local screen = {
  getUUID = function() return "screen-1" end,
  frame = function() return { x = 0, y = 0, w = 1000, h = 800 } end,
}

local app = { isHidden = function() return false end }
local function window(id)
  local none = function() return {} end
  return {
    id = function() return id end,
    screen = function() return screen end,
    application = function() return app end,
    isStandard = function() return true end,
    isMinimized = function() return false end,
    frame = function() return { x = 20, y = 20, w = 470, h = 720 } end,
    windowsToWest = none,
    windowsToEast = none,
    windowsToNorth = none,
    windowsToSouth = none,
  }
end
local windows = { window(1), window(2) }

test.stubModules({
  dropzones = { set = function() end, hide = function() end },
  windowops = { setFrame = function() end },
  recency = {
    visibleWindows = function() return windows end,
    sort = function(wins) return wins end,
  },
})

local focused = windows[1]
hs = test.hs({
  settings = {
    get = function(key)
      if key == "wm.monitorLayouts" then return { ["screen-1"] = "2-cols" } end
      if key == "wm.slotState" then
        return { order = { ["screen-1"] = { 1, 2 } }, split = { ["screen-1"] = 2 } }
      end
      return {}
    end,
    set = function() end,
  },
  screen = { allScreens = function() return { screen } end },
  mouse = { getCurrentScreen = function() return screen end },
  window = {
    focusedWindow = function() return focused end,
    visibleWindows = function() return windows end,
    filter = { new = function() return { subscribe = function() end } end },
  },
})

local wm = test.load("wm.lua")
wm.start()

local function state()
  local s = wm.internals().screens[1]
  local ids = {}
  for i, w in ipairs(s.slots) do ids[i] = w:id() end
  return table.concat(ids, ",") .. "|" .. s.split
end

assert(state() == "1,2|2", "unexpected start: " .. state())

wm.moveDir("east")
assert(state() == "2,1|1", "east did not move window 1 into the right region: " .. state())

wm.moveDir("east")
assert(state() == "2,1|1", "east from the right region changed state: " .. state())

wm.moveDir("north")
assert(state() == "2,1|1", "a vertical move crossed a column boundary: " .. state())

wm.moveDir("west")
assert(state() == "2,1|2", "west did not move window 1 back to the left region: " .. state())

focused = windows[2]
wm.moveDir("east")
assert(state() == "1,2|1", "window 2 did not land at the top of the right region: " .. state())

focused = windows[1]
wm.moveDir("east")
assert(state() == "1,2|0", "left region did not empty out: " .. state())

print("PASS: directional move crosses into an empty split region")
