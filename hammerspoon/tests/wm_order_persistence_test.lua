local test = dofile((debug.getinfo(1, "S").source:match("^@(.*/)") or "./")
  .. "support/harness.lua")
local timers, writes = {}, {}

local screen = {
  getUUID = function() return "screen-1" end,
  frame = function() return { x = 0, y = 0, w = 1000, h = 800 } end,
}

local app = { isHidden = function() return false end }
local function window(id)
  return {
    id = function() return id end,
    screen = function() return screen end,
    application = function() return app end,
    isStandard = function() return true end,
    isMinimized = function() return false end,
  }
end

local first, second = window(1), window(2)

test.stubModules({ layouts = {} })

hs = test.hs({
  settings = {
    get = function(key)
      if key == "wm.slotOrder" then return { ["screen-1"] = { 1, 2 } } end
      return {}
    end,
    set = function(key, value)
      local snapshot = { order = {}, split = {} }
      for screenID, ids in pairs(value.order) do
        snapshot.order[screenID] = { table.unpack(ids) }
      end
      for screenID, split in pairs(value.split) do snapshot.split[screenID] = split end
      writes[#writes + 1] = { key = key, value = snapshot }
    end,
  },
  timer = {
    doAfter = function(delay, fn)
      local timer = { delay = delay, fn = fn, stopped = false }
      function timer:stop() self.stopped = true end
      timers[#timers + 1] = timer
      return timer
    end,
  },
  screen = { allScreens = function() return { screen } end },
  mouse = { getCurrentScreen = function() return screen end },
  window = {
    focusedWindow = function() return first end,
    visibleWindows = function() return { first, second } end,
    filter = { new = function()
      return { subscribe = function() end }
    end },
  },
})

local wm = test.load("wm.lua")
wm.start()

wm.moveSlot(1) -- { 2, 1 }
wm.moveSlot(1) -- { 1, 2 }; cancels the first pending save
assert(#writes == 0, "slot mutations wrote settings synchronously")
assert(#timers == 2 and timers[1].stopped,
  "a newer mutation did not cancel the older save timer")

-- Deliberately invoke the cancelled callback: the generation guard must make
-- it harmless even if timer cancellation and delivery happen at the boundary.
timers[1].fn()
assert(#writes == 0, "a stale save callback persisted an older order")

timers[2].fn()
assert(#writes == 1, "the latest save did not persist exactly once")
assert(writes[1].key == "wm.slotState", "slot state was not persisted atomically")
assert(writes[1].value.order["screen-1"][1] == 1
    and writes[1].value.order["screen-1"][2] == 2,
  "the async save did not persist the latest order")

wm.moveSlot(1) -- { 2, 1 }; pending when the Lua environment shuts down
assert(type(hs.shutdownCallback) == "function", "shutdown flush was not installed")
hs.shutdownCallback()
assert(#writes == 2, "shutdown did not flush the pending order exactly once")
assert(writes[2].value.order["screen-1"][1] == 2
    and writes[2].value.order["screen-1"][2] == 1,
  "shutdown flush did not persist the latest order")

timers[3].fn()
assert(#writes == 2, "a timer wrote again after the shutdown flush")

print("PASS: slot persistence is async, latest-state-wins, and reload-safe")
