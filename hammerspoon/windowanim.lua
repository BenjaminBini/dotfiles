local windowops = require("windowops")

local M = {}

local native
local nativeLoadError
do
  local ok, result = pcall(require, "windowanim_native")
  if ok then native = result else nativeLoadError = result end
end

local warned = false

local function warnOnce(message)
  if warned then return end
  warned = true
  print("[wm] native window animation unavailable; using instant drop frames: "
    .. tostring(message))
end

local function payloadFor(changes)
  local payload = {}
  for i, change in ipairs(changes) do
    payload[i] = {
      pid = change.pid,
      id = change.win:id(),
      x = change.frame.x,
      y = change.frame.y,
      w = change.frame.w,
      h = change.frame.h,
    }
  end
  return payload
end

-- The animator sets frames from a background queue. Accessibility calls into
-- Hammerspoon's own windows (the console) run AppKit on that queue, which
-- aborts the process, so those windows snap on the main thread instead.
local function splitOwnWindows(changes, reason)
  local others = {}
  for _, change in ipairs(changes) do
    local app = change.win:application()
    local pid = app and app:pid()
    if pid == hs.processInfo.processID then
      windowops.setFrame(change.win, change.frame, 0, reason, change.before)
    else
      local copy = {}
      for key, value in pairs(change) do copy[key] = value end
      copy.pid = pid
      others[#others + 1] = copy
    end
  end
  return others
end

-- Apply one frame batch through the native display-paced animator. The caller
-- never owns native availability or error handling: any failure snaps the
-- entire batch to its final frames so a layout cannot be left half-applied.
function M.apply(changes, duration, reason, displayID)
  changes = splitOwnWindows(changes, reason)
  if #changes == 0 then return true end
  local failure = nativeLoadError or "native module is unavailable"
  if native then
    local ok, result, err = pcall(
      native.animate, payloadFor(changes), duration, displayID)
    if ok and result then
      for _, change in ipairs(changes) do
        windowops.logSetFrame(change.win, change.frame, duration, reason, change.before)
      end
      return true
    end
    failure = ok and err or result
  end

  warnOnce(failure)
  for _, change in ipairs(changes) do
    windowops.setFrame(change.win, change.frame, 0, reason, change.before)
  end
  return false, failure
end

function M.available()
  if not native then return false, nativeLoadError end
  local ok, result, err = pcall(native.available)
  if not ok then return false, result end
  return not not result, err
end

function M.stats()
  if not native then return nil end
  local ok, result = pcall(native.stats)
  return ok and result or nil
end

return M
