local source = debug.getinfo(1, "S").source
local testDir = source:match("^@(.*/)") or "./"

hs = { processInfo = { processID = 999 } }

local nativeCalls = {}
local logged, snapped = {}, {}
local nativeResult, nativeError = true, nil

package.loaded.windowanim = nil
package.loaded.windowanim_native = nil
package.loaded.windowops = nil

package.preload.windowanim_native = function()
  return {
    animate = function(payload, duration, displayID)
      nativeCalls[#nativeCalls + 1] = {
        payload = payload, duration = duration, displayID = displayID,
      }
      return nativeResult, nativeError
    end,
    available = function() return true end,
    stats = function() return { frames = 7 } end,
  }
end

package.preload.windowops = function()
  return {
    logSetFrame = function(win, frame, duration, reason, before)
      logged[#logged + 1] = {
        win = win, frame = frame, duration = duration, reason = reason, before = before,
      }
    end,
    setFrame = function(win, frame, duration, reason, before)
      snapped[#snapped + 1] = {
        win = win, frame = frame, duration = duration, reason = reason, before = before,
      }
    end,
  }
end

local function window(id, pid)
  local app = { pid = function() return pid end }
  return {
    id = function() return id end,
    application = function() return app end,
  }
end

local first, second = window(11, 101), window(22, 202)
local changes = {
  {
    win = first,
    before = { x = 1, y = 2, w = 300, h = 400 },
    frame = { x = 10, y = 20, w = 500, h = 600 },
  },
  {
    win = second,
    before = { x = 3, y = 4, w = 700, h = 800 },
    frame = { x = 30, y = 40, w = 900, h = 1000 },
  },
}

local windowanim = dofile(testDir .. "../windowanim.lua")
local usedNative = windowanim.apply(changes, 0.18, "drop", 42)
assert(usedNative, "available native animator was not used")
assert(#nativeCalls == 1 and nativeCalls[1].duration == 0.18,
  "frame batch was not submitted once with its duration")
assert(nativeCalls[1].displayID == 42,
  "frame batch was not paced by the requested display")
assert(nativeCalls[1].payload[1].pid == 101 and nativeCalls[1].payload[1].id == 11,
  "native payload lost the exact application/window identity")
assert(nativeCalls[1].payload[2].x == 30 and nativeCalls[1].payload[2].h == 1000,
  "native payload lost the target frame")
assert(#logged == 2 and #snapped == 0,
  "native animation did not preserve mutation logging without fallback writes")
assert(windowanim.available() and windowanim.stats().frames == 7,
  "native availability or timing statistics were not exposed")

local console = window(33, 999)
local mixed = {
  changes[1],
  { win = console, before = changes[2].before, frame = changes[2].frame },
}
nativeCalls, logged = {}, {}
assert(windowanim.apply(mixed, 0.18, "drop", 42), "mixed batch must still animate")
assert(#nativeCalls == 1 and #nativeCalls[1].payload == 1 and nativeCalls[1].payload[1].id == 11,
  "Hammerspoon's own window must never reach the background animator")
assert(#snapped == 1 and snapped[1].win == console and snapped[1].duration == 0,
  "Hammerspoon's own window must snap on the main thread")
nativeCalls = {}
assert(windowanim.apply({ mixed[2] }, 0.18, "drop") and #nativeCalls == 0,
  "a batch of only Hammerspoon windows must not call the animator")
snapped = {}

nativeResult, nativeError = nil, "test failure"
local fallbackUsed, fallbackError = windowanim.apply(changes, 0.18, "drop")
assert(not fallbackUsed and fallbackError == "test failure",
  "native failure was not reported to the caller")
assert(#snapped == 2 and snapped[1].duration == 0 and snapped[2].duration == 0,
  "native failure did not snap the complete batch instantly")

print("PASS: native window animation batches exact frames with instant fallback")
