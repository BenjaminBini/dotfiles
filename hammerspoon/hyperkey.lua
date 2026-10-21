local stallprobe = require("stallprobe")

local M = {}

local CAPS_LOCK_USAGE = "0x700000039"
local F18_USAGE = "0x70000006D"
local HIDUTIL = "/usr/bin/hidutil"
local F18 = hs.keycodes.map.f18
-- Two misses in a row release hyper: the first can be a release still queued
-- behind a main-thread stall.
local WATCHDOG_INTERVAL = 0.25
local WATCHDOG_MISSES = 2

-- Build with: native/build-keystate.sh
package.cpath = hs.configdir .. "/native/?.so;" .. package.cpath
local loaded, keystate = pcall(require, "keystate_native")
if not loaded then
  hs.printf("hyperkey: keystate_native unavailable, a missed F18 release keeps hyper stuck: %s", keystate)
  keystate = nil
end

local tap
local held = false
local watchdog
local shutdownInstalled = false
-- ponytail: one listener (hyperhint), make it a list when a second module needs it.
local listener

-- A failing listener is logged and skipped: the tap must still swap F18 for
-- the chord.
local function notify(kind, shift)
  if not listener then return end
  local ok, err = pcall(listener, kind, shift == true)
  if not ok then hs.printf("hyperkey: listener failed: %s", err) end
end

local function copyFlags(flags)
  local copy = {}
  for key, value in pairs(flags) do copy[key] = value end
  return copy
end

local function withHyper(flags)
  local copy = copyFlags(flags)
  copy.cmd, copy.alt, copy.ctrl = true, true, true
  return copy
end

local function modifierEvents(down, physicalFlags)
  local keys = down and { "ctrl", "alt", "cmd" } or { "cmd", "alt", "ctrl" }
  local flags = { shift = physicalFlags and physicalFlags.shift or nil }
  local events = {}
  for _, key in ipairs(keys) do
    flags[key] = down or nil
    events[#events + 1] = hs.eventtap.event
      .newKeyEvent(hs.keycodes.map[key], down)
      :setFlags(copyFlags(flags))
  end
  return events
end

-- The tap misses F18's release when macOS disables it during a main-thread
-- stall (Hammerspoon re-enables it silently) or when secure input hides keys
-- from it. Without this, every later key would carry the chord. Armed only
-- when the HID state shows F18 down at the press, so a key state that misses
-- the remapped key, or a synthetic F18, never releases a real hold.
local function watchRelease(onMissed)
  local misses = 0
  return hs.timer.doEvery(WATCHDOG_INTERVAL, function()
    misses = keystate.isDown(F18) and 0 or misses + 1
    if misses >= WATCHDOG_MISSES then onMissed() end
  end)
end

local function setHeld(nextHeld, physicalFlags)
  if held == nextHeld then return {} end
  held = nextHeld
  if watchdog then watchdog:stop(); watchdog = nil end
  if held and keystate and keystate.isDown(F18) then
    watchdog = watchRelease(function()
      hs.printf("hyperkey: F18 release never reached the tap, releasing hyper")
      for _, event in ipairs(setHeld(false)) do event:post() end
    end)
  end
  notify(held and "down" or "up", physicalFlags and physicalFlags.shift)
  if not held then
    physicalFlags = { shift = physicalFlags and physicalFlags.shift or nil }
  end
  return modifierEvents(held, physicalFlags)
end

local function installMapping()
  local mapping = string.format(
    [[{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":%s,"HIDKeyboardModifierMappingDst":%s}]}]],
    CAPS_LOCK_USAGE,
    F18_USAGE)
  local output, ok = hs.execute(HIDUTIL .. " property --set '" .. mapping .. "'")
  if not ok then
    hs.printf("hyperkey: hidutil mapping failed: %s", output)
  end
  return ok
end

function M.isHeld()
  return held
end

-- fn(kind, shift) runs inside the tap: "down" and "up" for hyper itself,
-- "key" for another key pressed during the hold, "mods" when another modifier
-- changes during it. It must return quickly, every key event waits on it.
function M.watch(fn)
  listener = fn
end

function M.stop()
  if tap then tap:stop(); tap = nil end
  for _, event in ipairs(setHeld(false)) do event:post() end
end

function M.start()
  M.stop()
  if not installMapping() then return false end

  local types = hs.eventtap.event.types
  tap = hs.eventtap.new({ types.keyDown, types.keyUp, types.flagsChanged }, stallprobe.wrap("hyperkey.tap", function(event)
    if event:getKeyCode() ~= F18 then
      -- The posted modifier events only reach Hammerspoon's own modifier view,
      -- not the system state, so hotkeys see the chord only on the key's flags.
      if held then
        local flags = event:getFlags()
        event:setFlags(withHyper(flags))
        local kind = event:getType()
        if kind == types.keyDown then
          notify("key")
        elseif kind == types.flagsChanged then
          notify("mods", flags.shift)
        end
      end
      return false
    end
    local replacements = {}
    if event:getType() == types.keyDown then
      replacements = setHeld(true, event:getFlags())
    elseif event:getType() == types.keyUp then
      replacements = setHeld(false, event:getFlags())
    end
    return true, replacements
  end)):start()

  if not shutdownInstalled then
    shutdownInstalled = true
    local previous = hs.shutdownCallback
    hs.shutdownCallback = function()
      M.stop()
      if previous then previous() end
    end
  end
  return true
end

return M
