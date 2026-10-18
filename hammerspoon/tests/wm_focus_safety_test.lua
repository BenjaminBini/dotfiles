local test = dofile((debug.getinfo(1, "S").source:match("^@(.*/)") or "./")
  .. "support/harness.lua")
local callbacks = {}
local raised = 0

local screen = {
  getUUID = function() return "screen-1" end,
  frame = function() return { x = 0, y = 0, w = 1000, h = 800 } end,
}

local app = {
  isHidden = function() return false end,
}

local function window(id)
  return {
    id = function() return id end,
    screen = function() return screen end,
    application = function() return app end,
    isStandard = function() return true end,
    isMinimized = function() return false end,
    frame = function() return { x = 0, y = 0, w = 1000, h = 800 } end,
  }
end

local first = window(1)
local focused = window(2)

test.stubModules({
  layouts = {
    usableFrame = function() return { x = 0, y = 0, w = 1000, h = 800 } end,
    frames = function(_, _, count)
      local frames = {}
      for i = 1, count do frames[i] = { x = 0, y = 0, w = 1000, h = 800 } end
      return frames
    end,
  },
  windowops = {
    raise = function(win)
      raised = raised + 1
      focused = win -- model an app that treats AXRaise as activation
    end,
    setFrame = function() end,
  },
})

hs = test.hs({
  settings = {
    get = function(key)
      return key == "wm.monitorLayouts" and { ["screen-1"] = "maxed" } or {}
    end,
    set = function() end,
  },
  timer = {
    doAfter = function() end,
  },
  screen = {
    allScreens = function() return { screen } end,
  },
  mouse = { getCurrentScreen = function() return screen end },
  window = {
    visibleWindows = function() return { first, focused } end,
    focusedWindow = function() return focused end,
    filter = { new = function()
      return {
        subscribe = function(_, events, fn)
          if type(events) == "string" then
            callbacks[events] = fn
          else
            for _, event in ipairs(events) do callbacks[event] = fn end
          end
        end,
      }
    end },
  },
})

local wm = test.load("wm.lua")
wm.start()

-- Startup and event-driven enforcement may adjust frames, but must not touch
-- cross-app z-order: some applications turn AXRaise into activation.
raised = 0
focused = window(2)
callbacks.windowCreated(focused)

assert(raised == 0, "automatic layout enforcement raised a window")
assert(focused:id() == 2, "automatic layout enforcement changed focus")

print("PASS: automatic layout enforcement preserves focus")
