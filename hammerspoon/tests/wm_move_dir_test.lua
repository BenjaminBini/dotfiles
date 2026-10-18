-- Directional slot move: the focused window swaps slots with its neighbour in
-- that direction, and nothing moves when there is no neighbour.
local test = dofile((debug.getinfo(1, "S").source:match("^@(.*/)") or "./")
  .. "support/harness.lua")

local screen = {
  getUUID = function() return "screen-1" end,
  frame = function() return { x = 0, y = 0, w = 1000, h = 800 } end,
}

local app = { isHidden = function() return false end }
local windows = {}

-- A 2-column layout: slot 1 sits left of slot 2, so a window's neighbours come
-- from where its slot puts it, exactly as the real geometry lookups do.
local columnOf -- assigned once wm is loaded

local function window(id)
  local w = {
    id = function() return id end,
    screen = function() return screen end,
    application = function() return app end,
    isStandard = function() return true end,
    isMinimized = function() return false end,
    windowsToNorth = function() return {} end,
    windowsToSouth = function() return {} end,
  }
  local function horizontal(step)
    return function(_, candidates)
      local wanted = columnOf(id) + step
      for _, candidate in ipairs(candidates) do
        if columnOf(candidate:id()) == wanted then return { candidate } end
      end
      return {}
    end
  end
  w.windowsToWest = horizontal(-1)
  w.windowsToEast = horizontal(1)
  return w
end

windows[1] = window(1)
windows[2] = window(2)

test.stubModules({
  layouts = {},
  windowops = { setFrame = function() end },
  recency = {
    visibleWindows = function() return { windows[1], windows[2] } end,
    sort = function(wins) return wins end,
  },
})

local focused = windows[1]
hs = test.hs({
  settings = {
    get = function(key)
      if key == "wm.slotState" then return { order = { ["screen-1"] = { 1, 2 } } } end
      return {}
    end,
  },
  screen = { allScreens = function() return { screen } end },
  mouse = { getCurrentScreen = function() return screen end },
  window = {
    focusedWindow = function() return focused end,
    visibleWindows = function() return { windows[1], windows[2] } end,
    filter = { new = function() return { subscribe = function() end } end },
  },
})

local wm = test.load("wm.lua")
wm.start()

columnOf = function(id)
  for i, w in ipairs(wm.internals().screens[1].slots) do
    if w:id() == id then return i end
  end
end

local function slots()
  local ids = {}
  for i, w in ipairs(wm.internals().screens[1].slots) do ids[i] = w:id() end
  return ids
end

assert(slots()[1] == 1 and slots()[2] == 2, "unexpected starting slot order")

wm.moveDir("east")
assert(slots()[1] == 2 and slots()[2] == 1, "moving east did not swap slots")

-- Window 1 is still the focused one; it now has no neighbour to its east.
wm.moveDir("east")
assert(slots()[1] == 2 and slots()[2] == 1, "a move with no neighbour reordered slots")

wm.moveDir("west")
assert(slots()[1] == 1 and slots()[2] == 2, "moving west did not swap back")

wm.moveDir("north")
assert(slots()[1] == 1 and slots()[2] == 2, "a vertical move swapped side-by-side windows")

print("PASS: directional move swaps with the neighbour and no-ops without one")
