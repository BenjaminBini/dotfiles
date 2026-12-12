local test = dofile((debug.getinfo(1, "S").source:match("^@(.*/)") or "./")
  .. "support/harness.lua")
local callbacks = {}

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

local function window(id, role)
  return {
    id = function() return id end,
    role = function() return role or "AXWindow" end,
  }
end

local oldest = window(1)
local newest = window(2)
local middle = window(3)
-- The filter keeps some destroyed windows; they answer no role.
local dead = window(4, "")

local filter = {
  -- Hammerspoon window filters return most recently focused first by default.
  getWindows = function() return { newest, middle, dead, oldest } end,
  subscribe = function(_, event, callback) callbacks[event] = callback end,
}

hs = {
  window = {
    filter = {
      default = filter,
      windowFocused = "windowFocused",
      windowDestroyed = "windowDestroyed",
    },
  },
}

local recency = test.load("recency.lua")
recency.start()

local visible = recency.visibleWindows()
assert(#visible == 3 and visible[3] == oldest, "a destroyed window was listed as visible")

local sorted = recency.sort({ oldest, newest, middle })
assert(sorted[1] == newest and sorted[2] == middle and sorted[3] == oldest,
  "recency did not preserve the window filter's focus order")

callbacks.windowFocused(oldest)
sorted = recency.sort({ oldest, newest, middle })
assert(sorted[1] == oldest, "focus event did not update recency")

callbacks.windowDestroyed(oldest)
sorted = recency.sort({ newest, middle })
assert(sorted[1] == newest, "destroy event did not prune recency")

print("PASS: focus recency does not depend on visual z-order")
