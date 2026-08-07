-- Virtual monitors: on a single physical screen, macOS Spaces stand in for
-- monitors (monitor N = Space N), created on demand.
-- macOS 15 broke hs.spaces.moveWindowToSpace and ignores CGEvent-synthesized
-- ctrl+arrows, so switching goes through System Events keystrokes and window
-- moves grab the title bar during a switch — the drag a human would do.

local M = {}

local SWITCH_WAIT = 500000 -- µs; space-switch animation

local ARROW_KEYCODE = { left = 123, right = 124 }

local function userSpaces(screen)
  local ids = {}
  for _, id in ipairs(hs.spaces.spacesForScreen(screen) or {}) do
    if hs.spaces.spaceType(id) == "user" then ids[#ids + 1] = id end
  end
  return ids
end

function M.count(screen) return #userSpaces(screen) end

function M.currentIndex(screen)
  local active = hs.spaces.activeSpaceOnScreen(screen)
  for i, id in ipairs(userSpaces(screen)) do
    if id == active then return i end
  end
  return 1
end

local function ensure(screen, n)
  while #userSpaces(screen) < n do
    if not hs.spaces.addSpaceToScreen(screen, true) then return false end
  end
  return true
end

local function pressArrows(delta)
  local code = ARROW_KEYCODE[delta > 0 and "right" or "left"]
  for _ = 1, math.abs(delta) do
    hs.osascript.applescript(
      string.format('tell application "System Events" to key code %d using control down', code))
    hs.timer.usleep(SWITCH_WAIT)
  end
end

-- Physically-held modifiers merge into the synthetic ctrl+arrow and break the
-- shortcut, so wait for the hotkey's modifiers to be released before acting.
local releaseTap
local function whenModsReleased(fn)
  local held = hs.eventtap.checkKeyboardModifiers()
  if not (held.cmd or held.alt or held.ctrl or held.shift) then
    fn()
    return
  end
  if releaseTap then releaseTap:stop() end
  releaseTap = hs.eventtap.new({ hs.eventtap.event.types.flagsChanged }, function(e)
    local f = e:getFlags()
    if not (f.cmd or f.alt or f.ctrl or f.shift) then
      releaseTap:stop()
      releaseTap = nil
      hs.timer.doAfter(0.05, fn)
    end
    return false
  end):start()
end

function M.switchTo(screen, n, done)
  if not ensure(screen, n) then return end
  whenModsReleased(function()
    pressArrows(n - M.currentIndex(screen))
    if done then done() end
  end)
end

-- Drag the window along while switching space. Only works for windows on the
-- current space (they must be visible to grab) — which is all callers need.
function M.moveWindow(win, screen, n, done)
  if not ensure(screen, n) then return end
  whenModsReleased(function()
    local delta = n - M.currentIndex(screen)
    if delta == 0 then
      if done then done() end
      return
    end

    local f = win:frame()
    local grab = { x = f.x + f.w / 2, y = f.y + 12 } -- title bar, clear of the buttons
    win:focus()
    hs.timer.usleep(100000)

    local types = hs.eventtap.event.types
    hs.eventtap.event.newMouseEvent(types.leftMouseDown, grab):post()
    hs.timer.usleep(150000)
    pressArrows(delta)
    hs.eventtap.event.newMouseEvent(types.leftMouseUp, grab):post()
    if done then done() end
  end)
end

return M
