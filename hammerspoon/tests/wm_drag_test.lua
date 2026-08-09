local callbacks, timers = {}, {}

package.preload.layouts = function() return {} end
package.preload.floating = function()
  return { isFloating = function() return false end }
end
package.preload.cycle = function()
  return { isActive = function() return false end }
end
package.preload.recency = function() return {} end
package.preload.toast = function() return {} end
package.preload.windowfocus = function() return {} end
package.preload.windowops = function() return {} end

hs = {
  settings = { get = function() return {} end },
  timer = {
    secondsSinceEpoch = function() return 0 end,
    doAfter = function(_, fn) timers[#timers + 1] = fn end,
  },
  screen = { allScreens = function() return {} end },
  window = {
    filter = { new = function()
      return {
        subscribe = function(_, events, fn)
          if type(events) == "string" then callbacks[events] = fn end
        end,
      }
    end },
    focusedWindow = function() return callbacks.fakeWin end,
  },
  eventtap = {
    event = { types = { leftMouseDragged = 1, leftMouseUp = 2 } },
    new = function(_, fn)
      callbacks.mouse = fn
      return { start = function() end }
    end,
  },
  execute = function() return "" end,
  json = { decode = function() return nil end },
}

local source = debug.getinfo(1, "S").source
local testDir = source:match("^@(.*/)") or "./"
local wm = dofile(testDir .. "../wm.lua")
wm.start()

local screenCalls = 0
local fakeScreen = { getUUID = function() return "screen-1" end }
local fakeWin = {
  screen = function()
    screenCalls = screenCalls + 1
    return fakeScreen
  end,
  id = function() return 42 end,
}
callbacks.fakeWin = fakeWin

local function event(kind)
  return { getType = function() return kind end }
end

callbacks.windowMoved(fakeWin)
assert(screenCalls > 0, "non-mouse moves should retain windowMoved enforcement")
screenCalls = 0

callbacks.mouse(event(hs.eventtap.event.types.leftMouseDragged))
callbacks.windowMoved(fakeWin)
assert(screenCalls == 0, "layout enforcement ran while mouse button was still held")

callbacks.mouse(event(hs.eventtap.event.types.leftMouseUp))
assert(#timers == 1, "mouse-up should schedule exactly one drop")
timers[1]()
assert(screenCalls > 0, "drop should enforce after mouse-up")

print("PASS: layout enforcement waits for mouse-up")
