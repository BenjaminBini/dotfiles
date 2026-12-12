local source = debug.getinfo(1, "S").source
local testDir = source:match("^@(.*/)") or "./"

-- Permanent floaters cannot be overridden. PiP is the sole intrinsic floater
-- that can be forced into the layout.
local floating = dofile(testDir .. "../floating.lua")

local function classificationWindow(opts)
  local app = {
    bundleID = function() return opts.bundleID or "test.app" end,
  }
  return {
    id = function() return opts.id end,
    title = function() return opts.title or "" end,
    isStandard = function() return opts.standard end,
    isMaximizable = function() return true end,
    application = function() return app end,
  }
end

local dialog = classificationWindow({ id = 1, standard = false })
local known = classificationWindow({
  id = 2,
  standard = true,
  bundleID = "com.apple.systempreferences",
})
local pip = classificationWindow({
  id = 3,
  standard = false,
  title = "Picture-in-Picture",
})
local ordinary = classificationWindow({ id = 4, standard = true })

assert(not floating.canToggle(dialog), "non-standard dialogs must be permanent floaters")
assert(floating.reason(dialog, { [1] = false }) == "non-standard",
  "manual state tiled a permanent dialog")
assert(not floating.canToggle(known), "known-floating apps must be permanent floaters")
assert(floating.reason(known, { [2] = false }) == "app-list",
  "manual state tiled a known-floating app")
assert(floating.canToggle(pip) and floating.reason(pip, {}) == "pip",
  "PiP should begin as a toggleable intrinsic floater")
assert(floating.reason(pip, { [3] = false }) == nil,
  "PiP could not be forced into tiling")
assert(floating.canToggle(ordinary) and floating.reason(ordinary, {}) == nil,
  "ordinary managed windows should remain toggleable")

local callbacks, timers, visible = {}, {}, {}
local now = 0
local filterArgument
local focused
local moved, hidden, focusedByWM = {}, {}, {}
local setFrameCalls = 0
local setFrameDurations = {}
local nativeAnimationCalls = 0
local dropzoneHides = 0
local executeCalls = 0

local function timer(delay, fn)
  local t = { delay = delay, fn = fn, stopped = false }
  function t:stop() self.stopped = true end
  timers[#timers + 1] = t
  return t
end

local function rect(x, y, w, h)
  return { x = x, y = y, w = w, h = h, center = { x = x + w / 2, y = y + h / 2 } }
end

local top = {
  getUUID = function() return "top" end,
  frame = function() return rect(0, 0, 100, 100) end,
}
local bottom = {
  getUUID = function() return "bottom" end,
  frame = function() return rect(0, 200, 100, 100) end,
}
local screens = { bottom, top } -- deliberately opposite the expected order

local function app(pid, bundle)
  local result = { hidden = false, windows = {} }
  function result:pid() return pid end
  function result:bundleID() return bundle end
  function result:name() return bundle end
  function result:isHidden() return self.hidden end
  function result:allWindows() return self.windows end
  return result
end

local currentApp = app(10, "current.app")
local knownApp = app(20, "com.apple.systempreferences")
local dialogApp = app(30, "dialog.app")
local pipApp = app(40, "pip.app")
local bottomApp = app(50, "bottom.app")

local function window(id, owner, screen, standard, title, frame)
  local result = {
    _screen = screen,
    _frame = frame,
    _standard = standard,
    _title = title or "Window",
    screenCalls = 0,
  }
  function result:id() return id end
  function result:application() return owner end
  function result:screen() self.screenCalls = self.screenCalls + 1; return self._screen end
  function result:isStandard() return self._standard end
  function result:isMinimized() return false end
  function result:isMaximizable() return true end
  function result:title() return self._title end
  function result:frame() return self._frame end
  owner.windows[#owner.windows + 1] = result
  visible[#visible + 1] = result
  return result
end

local dragged = window(101, currentApp, top, true, "Dragged", rect(20, 0, 50, 100))
local focusOther = window(102, currentApp, top, true, "Other", rect(50, 0, 50, 100))
local bottomWin = window(103, bottomApp, bottom, true, "Bottom", rect(0, 200, 100, 100))
local knownWin = window(104, knownApp, top, true, "Settings", rect(10, 10, 40, 40))
local dialogWin = window(105, dialogApp, top, false, "Dialog", rect(15, 15, 40, 40))
local pipWin = window(106, pipApp, top, false, "Picture-in-Picture", rect(20, 20, 40, 40))
focused = dragged

package.loaded.layouts = nil
package.loaded.dropzones = nil
package.loaded.floating = floating
package.loaded.cycle = nil
package.loaded.recency = nil
package.loaded.toast = nil
package.loaded.windowfocus = nil
package.loaded.windowanim = nil
package.loaded.windowops = nil

package.preload.layouts = function()
  return {
    names = { "grid" },
    isSplit = function() return false end,
    usableFrame = function(screen) return screen:frame() end,
    frames = function(_, frame, count)
      local result = {}
      for i = 1, count do
        local width = frame.w / count
        result[i] = rect(frame.x + (i - 1) * width, frame.y, width, frame.h)
      end
      return result
    end,
  }
end
package.preload.dropzones = function()
  return {
    set = function() end,
    hide = function() dropzoneHides = dropzoneHides + 1 end,
  }
end
package.preload.cycle = function() return { isActive = function() return false end } end
package.preload.recency = function()
  return { visibleWindows = function() return visible end, sort = function(wins) return wins end }
end
package.preload.toast = function() return { show = function() end } end
package.preload.windowfocus = function()
  return { focus = function(win) focusedByWM[#focusedByWM + 1] = win end }
end
package.preload.windowanim = function()
  return {
    apply = function(changes, duration)
      nativeAnimationCalls = nativeAnimationCalls + 1
      for _, change in ipairs(changes) do
        setFrameCalls = setFrameCalls + 1
        setFrameDurations[#setFrameDurations + 1] = duration
        local frame = change.frame
        change.win._frame = rect(frame.x, frame.y, frame.w, frame.h)
      end
      return true
    end,
  }
end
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
package.preload.windowops = function()
  return {
    setFrame = function(win, frame, duration)
      setFrameCalls = setFrameCalls + 1
      setFrameDurations[#setFrameDurations + 1] = duration
      win._frame = rect(frame.x, frame.y, frame.w, frame.h)
    end,
    moveToScreen = function(win, screen)
      moved[#moved + 1] = win
      win._screen = screen
    end,
    hideApp = function(owner)
      hidden[#hidden + 1] = owner
      owner.hidden = true
    end,
    raise = function() end,
  }
end

local screenWatcherCallback
hs = {
  settings = {
    get = function(key)
      if key == "wm.monitorLayouts" then return { top = "grid", bottom = "grid" } end
      return {}
    end,
    set = function() end,
  },
  timer = {
    secondsSinceEpoch = function() return now end,
    doAfter = timer,
  },
  screen = {
    allScreens = function() return screens end,
    watcher = {
      new = function(fn)
        screenWatcherCallback = fn
        return { start = function() end }
      end,
    },
  },
  mouse = {
    getCurrentScreen = function() return top end,
    absolutePosition = function() end,
  },
  window = {
    visibleWindows = function() return visible end,
    focusedWindow = function() return focused end,
    filter = {
      new = function(arg)
        filterArgument = arg
        return {
          subscribe = function(_, events, fn)
            if type(events) == "table" then
              for _, event in ipairs(events) do callbacks[event] = fn end
            else
              callbacks[events] = fn
            end
          end,
        }
      end,
    },
  },
  eventtap = {
    event = { types = { leftMouseDragged = 1, leftMouseUp = 2 } },
    new = function(_, fn)
      callbacks.mouse = fn
      return { start = function() end }
    end,
  },
  execute = function() executeCalls = executeCalls + 1; return "" end,
  json = { decode = function() return nil end },
  -- The layout publish starts with an asynchronous display query.
  task = {
    new = function(_, _, args)
      if args and args[1] == "--query" then executeCalls = executeCalls + 1 end
      return { start = function() return true end }
    end,
  },
  printf = function() end,
}

local wm = dofile(testDir .. "../wm.lua")
wm.start()
assert(filterArgument == true, "continuous enforcement did not subscribe to all windows")
assert(wm.rotate == nil, "the removed rotate command is still exported")

-- Equal-X screens are ordered top-to-bottom.
wm.focusMonitor(1)
assert(focusedByWM[#focusedByWM] == dragged, "equal-X monitor order did not use y as tie-breaker")

local function event(kind)
  return { getType = function() return kind end }
end

local function slotIDs(wins)
  local ids = {}
  for i, win in ipairs(wins) do ids[i] = win:id() end
  return table.concat(ids, ",")
end

-- Startup moved a top-screen frame and suppressed that screen, but a real
-- move on the unsuppressed bottom screen must still be processed.
local bottomCalls = bottomWin.screenCalls
callbacks.windowMoved(bottomWin)
assert(bottomWin.screenCalls > bottomCalls,
  "suppression on one monitor swallowed a move on another")

-- The exact window is captured at drag start. A paused drag remains active,
-- and a mouse-up during suppression retries through an extended deadline.
focused = dragged
callbacks.mouse(event(hs.eventtap.event.types.leftMouseDragged))
local slotsBeforePause = slotIDs(wm.internals().screens[1].slots)
callbacks.windowMoved(dragged)
assert(slotIDs(wm.internals().screens[1].slots) == slotsBeforePause,
  "a paused still-held drag was enforced before mouse-up")
focused = focusOther
callbacks.mouse(event(hs.eventtap.event.types.leftMouseUp))

local mouseUpTimer
for _, pending in ipairs(timers) do
  if pending.delay == 0.05 and not pending.stopped then mouseUpTimer = pending end
end
assert(mouseUpTimer, "mouse-up did not schedule AX-frame settling")
mouseUpTimer.fn()
local firstRetry = timers[#timers]
assert(firstRetry.delay > 1, "a suppressed drop was not deferred to its monitor deadline")

now = 1.0
dragged._frame = rect(25, 0, 50, 100)
callbacks.windowCreated(dragged) -- extends top suppression to now + 1.2
dragged._frame = rect(50, 0, 50, 100) -- user's eventual drop on slot 2
now = 1.21
focused = knownWin
callbacks.mouse(event(hs.eventtap.event.types.leftMouseDragged))
local slotsBeforeSecondDrag = slotIDs(wm.internals().screens[1].slots)
firstRetry.fn()
assert(slotIDs(wm.internals().screens[1].slots) == slotsBeforeSecondDrag,
  "a deferred drop enforced while a newer drag was still held")
callbacks.mouse(event(hs.eventtap.event.types.leftMouseUp))
local floatingFinish, capturedFinish = timers[#timers - 1], timers[#timers]
floatingFinish.fn()
capturedFinish.fn()
local extendedRetry = timers[#timers]
assert(extendedRetry ~= capturedFinish and extendedRetry.delay > 0.9,
  "a held deferred drop did not resume against the extended deadline")

now = 2.21
local durationsBeforeDrop = #setFrameDurations
local nativeCallsBeforeDrop = nativeAnimationCalls
extendedRetry.fn()
assert(#setFrameDurations > durationsBeforeDrop,
  "drop reorder did not produce a frame change for animation verification")
assert(nativeAnimationCalls == nativeCallsBeforeDrop + 1,
  "drop reorder did not submit one native animation batch")
for i = durationsBeforeDrop + 1, #setFrameDurations do
  assert(setFrameDurations[i] == 0.18,
    "drop reorder did not use the drop-specific animation duration")
end
local slots = wm.internals().screens[1].slots
assert(slots[1] == focusOther and slots[2] == dragged,
  "mouse-up re-looked up focus instead of re-slotting the captured drag window")

-- Multi-monitor push-away moves every other app's visible window, even when
-- each is intrinsically floating, without reapplying managed memberships.
now = 10
focused = dragged
moved = {}
local framesBeforePush = setFrameCalls
wm.pushAway()
local movedIDs = {}
for _, win in ipairs(moved) do movedIDs[win:id()] = true end
assert(movedIDs[knownWin:id()] and movedIDs[dialogWin:id()] and movedIDs[pipWin:id()],
  "multi-monitor push-away omitted floating or non-standard windows")
assert(not movedIDs[dragged:id()] and not movedIDs[focusOther:id()],
  "multi-monitor push-away moved the current app")
assert(setFrameCalls == framesBeforePush,
  "floating-only push-away reapplied managed source/destination memberships")

-- Single-monitor mode hides every other visible application once.
for _, win in ipairs({ knownWin, dialogWin, pipWin }) do win._screen = top end
for _, owner in ipairs({ knownApp, dialogApp, pipApp }) do owner.hidden = false end
screens = { top }
hidden = {}
wm.pushAway()
assert(#hidden == 3, "single-monitor push-away did not hide every other visible app")

-- Permanent floaters ignore the toggle, while PiP can be forced tiled and is
-- then handled by the all-window continuous-enforcement callbacks.
screens = { top, bottom }
for _, owner in ipairs({ knownApp, dialogApp, pipApp }) do owner.hidden = false end
focused = dialogWin
wm.toggleFloat()
assert(wm.internals().manual[dialogWin:id()] == nil,
  "toggleFloat overrode a permanent dialog")
focused = knownWin
wm.toggleFloat()
assert(wm.internals().manual[knownWin:id()] == nil,
  "toggleFloat overrode a permanent known-floating app")
focused = pipWin
wm.toggleFloat()
assert(wm.internals().manual[pipWin:id()] == false,
  "toggleFloat did not force PiP into tiling")
now = 20
local createCalls = pipWin.screenCalls
callbacks.windowCreated(pipWin)
assert(pipWin.screenCalls > createCalls,
  "forced-tiled non-standard PiP did not receive create enforcement")
local pipCalls = pipWin.screenCalls
callbacks.windowMoved(pipWin)
assert(pipWin.screenCalls > pipCalls,
  "forced-tiled non-standard PiP did not receive move enforcement")
callbacks.windowDestroyed(pipWin)
assert(wm.internals().manual[pipWin:id()] == nil,
  "destroy enforcement did not clear a non-standard PiP override")

-- A window destroyed while its drop is deferred must be ignored without
-- touching stale accessibility userdata.
local doomedApp = app(60, "doomed.app")
local doomed = window(107, doomedApp, top, true, "Doomed", rect(25, 0, 25, 100))
focused = doomed
callbacks.windowCreated(doomed) -- layout correction suppresses top
callbacks.mouse(event(hs.eventtap.event.types.leftMouseDragged))
callbacks.mouse(event(hs.eventtap.event.types.leftMouseUp))
local doomedSettle = timers[#timers]
doomedSettle.fn()
local doomedRetry = timers[#timers]
for i = #visible, 1, -1 do
  if visible[i] == doomed then table.remove(visible, i) end
end
callbacks.windowDestroyed(doomed)
doomed.id = function() error("stale window id accessed") end
doomed.screen = function() error("stale window screen accessed") end
doomed.application = function() error("stale window app accessed") end
doomed.title = function() error("stale window title accessed") end
doomed.isStandard = function() error("stale window role accessed") end
now = 21.21
assert(pcall(doomedRetry.fn), "destroyed deferred drop touched stale window userdata")
assert(not slotIDs(wm.internals().screens[1].slots):match("107"),
  "destroyed deferred drop restored a dead slot")

-- Screen changes are debounced with a generation guard; the settled refresh
-- waits out an active drag, then clears and rebuilds connected displays.
focused = knownWin
callbacks.mouse(event(hs.eventtap.event.types.leftMouseDragged))
local beforeWatch = #timers
screenWatcherCallback()
screenWatcherCallback()
local staleRefresh, settledRefresh = timers[beforeWatch + 1], timers[beforeWatch + 2]
assert(staleRefresh.stopped, "a newer screen change did not cancel the prior debounce timer")
screens = { top }
local hidesBefore = dropzoneHides
local publishesBefore = executeCalls
staleRefresh.fn()
assert(dropzoneHides == hidesBefore, "a stale screen refresh callback mutated drop zones")
settledRefresh.fn()
assert(dropzoneHides == hidesBefore,
  "screen refresh reapplied layouts while a drag was still held")
callbacks.mouse(event(hs.eventtap.event.types.leftMouseUp))
local resumedRefresh = timers[#timers]
assert(resumedRefresh.delay == 0.3,
  "screen refresh was not resumed through the display-settle debounce")
now = now + 0.3
resumedRefresh.fn()
assert(dropzoneHides == hidesBefore + 1,
  "settled screen refresh did not clear stale drop zones")
assert(executeCalls == publishesBefore + 1,
  "settled screen refresh did not republish SketchyBar layout state")

print("PASS: review regressions for suppression, push-away, floating, and screens")
