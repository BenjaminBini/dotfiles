local test = dofile((debug.getinfo(1, "S").source:match("^@(.*/)") or "./")
  .. "support/harness.lua")
local captured = {}

local screen = {
  getUUID = function() return "screen-1" end,
  frame = function() return { x = 0, y = 0, w = 1000, h = 800 } end,
}

local app = {
  name = function() return "Test App" end,
  isHidden = function() return false end,
}

local function window(id, isFloating)
  return {
    floating = isFloating,
    id = function() return id end,
    screen = function() return screen end,
    application = function() return app end,
    isStandard = function() return true end,
    isMinimized = function() return false end,
    title = function() return "Window " .. id end,
  }
end

local managed = window(1, false)
local floating = window(2, true)

test.stubModules({
  layouts = {},
  floating = { isFloating = function(win) return win.floating end },
  cycle = {
    isActive = function() return false end,
    press = function(opts) captured[opts.key] = opts.list() end,
  },
  recency = {
    visibleWindows = function() return { managed, floating } end,
    sort = function(wins) return wins end,
  },
})

hs = test.hs({
  screen = {
    allScreens = function() return { screen } end,
    getCurrentScreen = function() return screen end,
  },
  mouse = { getCurrentScreen = function() return screen end },
  window = {
    visibleWindows = function() return { managed, floating } end,
    focusedWindow = function() return managed end,
  },
})

local wm = test.load("wm.lua")

wm.cycleFocus(1, {})
assert(#captured.monitor == 2, "monitor list should include standard floating windows")
assert(captured.monitor[1] == managed, "managed windows should retain slot order")
assert(captured.monitor[2] == floating, "floating windows should follow managed windows")

wm.cycleFocusAll(1, {})
assert(#captured.all == 2, "all-window list should include standard floating windows")

print("PASS: focus lists include standard floating windows")
