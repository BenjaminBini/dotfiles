-- Holds back window and screen refreshes for a few seconds after the Mac wakes.
-- Right after a wake, apps answer accessibility calls late or not at all, and
-- the displays reconnect in a burst of screen events. Refreshing then blocks
-- the main thread on AX calls until macOS reports Hammerspoon as hung.
-- Modules check quiet() and skip their refresh; onSettled callbacks run once
-- the quiet period ends, to redo everything that was skipped.

local stallprobe = require("stallprobe")

local M = {}

local QUIET = 5 -- seconds after a wake during which refreshes are skipped

local quietUntil = 0
local callbacks = {}
local watcher, settleTimer

function M.quiet()
  return hs.timer.secondsSinceEpoch() < quietUntil
end

function M.onSettled(fn)
  callbacks[#callbacks + 1] = fn
end

local function settle()
  settleTimer = nil
  for _, fn in ipairs(callbacks) do fn() end
end

local function onEvent(event)
  local w = hs.caffeinate.watcher
  if event ~= w.systemDidWake and event ~= w.screensDidWake and event ~= w.screensDidUnlock then return end
  quietUntil = hs.timer.secondsSinceEpoch() + QUIET
  if settleTimer then settleTimer:stop() end
  settleTimer = hs.timer.doAfter(QUIET, stallprobe.wrap("wakeguard.settle", settle))
end

function M.start()
  watcher = hs.caffeinate.watcher.new(onEvent)
  watcher:start()
end

return M
