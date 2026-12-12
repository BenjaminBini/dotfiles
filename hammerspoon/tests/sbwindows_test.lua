local test = dofile((debug.getinfo(1, "S").source:match("^@(.*/)") or "./")
  .. "support/harness.lua")

package.preload.stallprobe = function()
  return { wrap = function(_, fn) return fn end, start = function() end }
end
package.preload.wakeguard = function()
  return {
    quiet = function() return false end,
    onSettled = function() end,
    start = function() end,
  }
end

local filterCalls = 0
local visibleCalls = 0

local app = { name = function() return "Example" end }
local screen = { id = function() return 1 end }
local win = {
  id = function() return 42 end,
  application = function() return app end,
  screen = function() return screen end,
  isStandard = function() return true end,
}

local filter = {
  getWindows = function()
    filterCalls = filterCalls + 1
    return { win }
  end,
  subscribe = function() end,
}

os = {
  getenv = function() return "/tmp" end,
  rename = function() return true end,
}
io = {
  open = function()
    return { write = function() end, close = function() end }
  end,
}

hs = {
  window = {
    focusedWindow = function() return win end,
    visibleWindows = function()
      visibleCalls = visibleCalls + 1
      return { win }
    end,
    filter = {
      default = filter,
      windowCreated = "windowCreated",
      windowDestroyed = "windowDestroyed",
      windowFocused = "windowFocused",
      windowUnfocused = "windowUnfocused",
      windowMinimized = "windowMinimized",
      windowUnminimized = "windowUnminimized",
      windowHidden = "windowHidden",
      windowUnhidden = "windowUnhidden",
      windowTitleChanged = "windowTitleChanged",
      windowMoved = "windowMoved",
    },
  },
  timer = {
    doAfter = function() return { stop = function() end } end,
  },
  spaces = {
    watcher = { new = function() return { start = function() end } end },
  },
  screen = {
    watcher = { new = function() return { start = function() end } end },
  },
  json = { encode = function() return "payload" end },
  task = {
    new = function() return { start = function() end } end,
  },
  printf = function() end,
}

local sbwindows = test.load("sbwindows.lua")
sbwindows.start()

assert(filterCalls == 1, "SketchyBar publication did not use the window-filter cache")
assert(visibleCalls == 0, "SketchyBar publication performed a full visible-windows sweep")

print("PASS: SketchyBar publication uses the window-filter cache")
