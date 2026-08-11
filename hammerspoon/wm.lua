-- Per-monitor layout engine. Each monitor optionally has a layout that its
-- managed windows continuously snap into (see CONTEXT.md for the language).

local layouts = require("layouts")
local floating = require("floating")
local cycle = require("cycle")
local recency = require("recency")
local toast = require("toast")
local windowfocus = require("windowfocus")
local windowops = require("windowops")

local M = {}

local SETTINGS_KEY = "wm.monitorLayouts"

local layoutOf = hs.settings.get(SETTINGS_KEY) or {} -- screen UUID -> layout name
local order = {}    -- screen UUID -> array of window ids (slot 1 first)
local manual = {}   -- window id -> forced float (true) / tile (false)

-- windowMoved events are ignored until this deadline while we set frames
-- ourselves. A deadline can't leak the way a counter with delayed decrements
-- can (a lost callback would disable drag-snap for the whole session).
local suppressUntil = 0

local function suppress(secs)
  local deadline = hs.timer.secondsSinceEpoch() + secs
  if deadline > suppressUntil then suppressUntil = deadline end
end

local function suppressed()
  return hs.timer.secondsSinceEpoch() < suppressUntil
end

local ANIM = 0.2 -- seconds; layout moves animate, everything else is instant

-- Left to right, so monitor 1/2/3 always means the same physical screen.
local function orderedScreens()
  local screens = hs.screen.allScreens()
  table.sort(screens, function(a, b) return a:frame().x < b:frame().x end)
  return screens
end

local function uuid(screen) return screen:getUUID() end

local function currentScreen()
  local win = hs.window.focusedWindow()
  return win and win:screen() or hs.mouse.getCurrentScreen()
end

local function isManaged(win)
  return not floating.isFloating(win, manual)
end

local function managedOnScreen(screen)
  local wins = {}
  for _, win in ipairs(hs.window.visibleWindows()) do
    local ws = win:screen()
    local app = win:application()
    if ws and uuid(ws) == uuid(screen)
        and not win:isMinimized() and not (app and app:isHidden())
        and not floating.isFloating(win, manual) then
      wins[#wins + 1] = win
    end
  end
  return wins
end

-- Focus lists include every ordinary visible window, including windows that
-- float. Floating is a layout decision; it must not make a window unreachable
-- from keyboard focus navigation.
local function focusableOnScreen(screen)
  local targetUUID = uuid(screen)
  local wins = {}
  for _, win in ipairs(recency.visibleWindows()) do
    local ws = win:screen()
    local app = win:application()
    if ws and uuid(ws) == targetUUID and win:isStandard()
        and not win:isMinimized() and not (app and app:isHidden()) then
      wins[#wins + 1] = win
    end
  end
  return wins
end

-- Monitor focus follows the actual z-order, not the layout's slot
-- order. A monitor without a layout still has a reconciled slot list, but it
-- must not override the window the user most recently brought to the front.
local function frontmostOnScreen(screen)
  local targetUUID = uuid(screen)
  for _, win in ipairs(hs.window.orderedWindows()) do
    local ws = win:screen()
    local app = win:application()
    if ws and uuid(ws) == targetUUID and win:isStandard()
        and not win:isMinimized() and not (app and app:isHidden()) then
      return win
    end
  end
end

local function removeFromOrders(id)
  local affected = {}
  for screenUUID, list in pairs(order) do
    for i = #list, 1, -1 do
      if list[i] == id then
        table.remove(list, i)
        affected[screenUUID] = true
      end
    end
  end
  return affected
end

-- Slot list reconciled with reality: known ids in their recorded order minus
-- the dead ones, then newcomers by id. Pure — callers decide whether the
-- result is written back, so read-only views can ask without side effects.
local function slotOrder(list, live)
  local byId = {}
  for _, w in ipairs(live) do byId[w:id()] = w end

  local wins, seen = {}, {}
  for _, wid in ipairs(list or {}) do
    if byId[wid] and not seen[wid] then
      seen[wid] = true
      wins[#wins + 1] = byId[wid]
    end
  end

  local newcomers = { table.unpack(live) }
  table.sort(newcomers, function(a, b) return a:id() < b:id() end)
  for _, w in ipairs(newcomers) do
    if not seen[w:id()] then wins[#wins + 1] = w end
  end
  return wins
end

-- Sync a screen's slot list with reality. Returns the windows in slot order.
local function reconcile(screen)
  local id = uuid(screen)
  local wins = slotOrder(order[id], managedOnScreen(screen))

  local list = {}
  for i, w in ipairs(wins) do list[i] = w:id() end
  order[id] = list
  return wins
end

-- Raising a window brings it to the front. Preserve the longest suffix that
-- is already in the desired relative order, then raise only the prefix in
-- reverse. A fully correct z-order returns zero; the worst case is N - 1.
local function overlappingRaiseCount(wins)
  if #wins < 2 then return 0 end

  local wanted, currentPosition = {}, {}
  for _, win in ipairs(wins) do wanted[win:id()] = true end

  local position = 0
  for _, win in ipairs(hs.window.orderedWindows()) do
    if wanted[win:id()] then
      position = position + 1
      currentPosition[win:id()] = position
    end
  end

  for _, win in ipairs(wins) do
    if not currentPosition[win:id()] then return #wins - 1 end
  end

  local keepFrom = #wins
  local lastPosition = currentPosition[wins[#wins]:id()]
  for i = #wins - 1, 1, -1 do
    local candidatePosition = currentPosition[wins[i]:id()]
    if candidatePosition >= lastPosition then break end
    keepFrom = i
    lastPosition = candidatePosition
  end
  return keepFrom - 1
end

local function apply(screen)
  local name = layoutOf[uuid(screen)]
  local wins = reconcile(screen)
  if not name or #wins == 0 then return end

  local frames = layouts.frames(name, layouts.usableFrame(screen), #wins)
  local frameChanges = {}
  for i, win in ipairs(wins) do
    local cur, f = win:frame(), frames[i]
    if math.abs(cur.x - f.x) > 1 or math.abs(cur.y - f.y) > 1
        or math.abs(cur.w - f.w) > 1 or math.abs(cur.h - f.h) > 1 then
      frameChanges[#frameChanges + 1] = { win = win, frame = f, before = cur }
    end
  end

  if #frameChanges > 0 then
    -- Must outlive the animation plus the windowfilter's ~0.5s move-coalescing,
    -- or the animation's own windowMoved re-triggers enforcement in a loop.
    suppress(ANIM + 1.0)
    for _, change in ipairs(frameChanges) do
      windowops.setFrame(change.win, change.frame, ANIM, "enforce-layout", change.before)
    end
  end

  if name == "stacked" or name == "maxed" then
    for i = overlappingRaiseCount(wins), 1, -1 do
      windowops.raise(wins[i], "enforce-overlapping-layout")
    end
  end
end

local function applyAllAtStartup()
  for _, screen in ipairs(orderedScreens()) do apply(screen) end
end

local function applyAffected(screenUUIDs)
  for _, screen in ipairs(orderedScreens()) do
    if screenUUIDs[uuid(screen)] then apply(screen) end
  end
end

-- A dragged window takes the slot it was dropped on.
local function dropReorder(win)
  local screen = win:screen()
  local name = layoutOf[uuid(screen)]
  local before = table.concat(order[uuid(screen)] or {}, ",")
  local affected = removeFromOrders(win:id())
  affected[uuid(screen)] = true

  if name then
    local wins = reconcile(screen) -- re-appends the dragged window
    local frames = layouts.frames(name, layouts.usableFrame(screen), #wins)
    local cur = win:frame()
    local c = cur.center
    local best, bestDist = 1, math.huge
    for i, f in ipairs(frames) do
      local dx = c.x - (f.x + f.w / 2)
      local dy = c.y - (f.y + f.h / 2)
      local d = dx * dx + dy * dy
      if d < bestDist then best, bestDist = i, d end
    end
    local list = order[uuid(screen)]
    for i = #list, 1, -1 do
      if list[i] == win:id() then table.remove(list, i) end
    end
    table.insert(list, best, win:id())

    -- Same order and already in its slot: nothing to do. Skipping enforcement
    -- avoids z-order churn from stacked/maxed's raise on every mouse-up.
    local f = frames[best]
    if table.concat(list, ",") == before
        and math.abs(cur.x - f.x) <= 1 and math.abs(cur.y - f.y) <= 1
        and math.abs(cur.w - f.w) <= 1 and math.abs(cur.h - f.h) <= 1 then
      return
    end
  end
  applyAffected(affected)
end

-- ============================================================
-- Commands
-- ============================================================

-- Tells SketchyBar each display's layout, keyed by SketchyBar's own
-- arrangement id (mapped via display UUID), e.g. LAYOUT_2=grid.
local SKETCHYBAR = "/opt/homebrew/bin/sketchybar"

local function notifySketchybar()
  local out = hs.execute(SKETCHYBAR .. " --query displays 2>/dev/null")
  local ok, displays = pcall(hs.json.decode, out or "")
  if not ok or type(displays) ~= "table" then return end

  local arrByUUID = {}
  for _, d in ipairs(displays) do arrByUUID[d.UUID:upper()] = d["arrangement-id"] end

  local args = { "--trigger", "wm_layout_change" }
  for _, screen in ipairs(hs.screen.allScreens()) do
    local arr = arrByUUID[uuid(screen):upper()]
    if arr then
      args[#args + 1] = string.format("LAYOUT_%d=%s", arr, layoutOf[uuid(screen)] or "none")
    end
  end
  hs.task.new(SKETCHYBAR, nil, args):start()
end

-- Tells SketchyBar whether the focused window floats: FLOAT=float|tile|none.
local function notifyFloat()
  local win = hs.window.focusedWindow()
  local state = "none"
  if win then state = floating.isFloating(win, manual) and "float" or "tile" end
  hs.task.new(SKETCHYBAR, nil, { "--trigger", "wm_float_change", "FLOAT=" .. state }):start()
end

-- Read-only view of the engine's state for the debug panel, monitors left to
-- right. Slot lists are computed, not written back: inspecting must not move
-- windows or reorder slots.
function M.internals()
  local screens = {}
  for i, screen in ipairs(orderedScreens()) do
    screens[i] = {
      screen = screen,
      layout = layoutOf[uuid(screen)],
      slots = slotOrder(order[uuid(screen)], managedOnScreen(screen)),
      focusable = focusableOnScreen(screen),
    }
  end

  local manualCopy = {}
  for id, forced in pairs(manual) do manualCopy[id] = forced end

  return { screens = screens, manual = manualCopy, suppressed = suppressed() }
end

-- Called by the sketchybar item on its init to pull the current state.
M.sketchybarSync = function()
  notifySketchybar()
  notifyFloat()
end

function M.setLayout(name)
  local screen = currentScreen()
  layoutOf[uuid(screen)] = name
  hs.settings.set(SETTINGS_KEY, layoutOf)
  notifySketchybar()

  local win = hs.window.focusedWindow()
  if win and win:screen() == screen and isManaged(win) then
    if name then -- promote the focused window to main (slot 1)
      reconcile(screen)
      removeFromOrders(win:id())
      table.insert(order[uuid(screen)], 1, win:id())
    else
      windowops.raise(win, "disable-layout")
    end
  end
  apply(screen)
  toast.show("Layout: " .. (name or "none"), screen)
end

function M.cycleLayout()
  local cur = layoutOf[uuid(currentScreen())]
  local next = layouts.names[1]
  for i, name in ipairs(layouts.names) do
    if name == cur then next = layouts.names[i + 1] end -- nil after last = none
  end
  M.setLayout(cur == layouts.names[#layouts.names] and nil or next)
end

function M.rotate()
  local screen = currentScreen()
  local list = order[uuid(screen)]
  reconcile(screen)
  if list and #list > 1 then
    table.insert(list, 1, table.remove(list))
    apply(screen)
  end
end

function M.moveSlot(delta)
  local win = hs.window.focusedWindow()
  if not win then return end
  local screen = win:screen()
  reconcile(screen)
  local list = order[uuid(screen)]
  for i, id in ipairs(list) do
    if id == win:id() then
      local j = ((i - 1 + delta) % #list) + 1
      list[i], list[j] = list[j], list[i]
      apply(screen)
      return
    end
  end
end

function M.moveToMonitor(n)
  local win = hs.window.focusedWindow()
  if not win then return end

  local screen = orderedScreens()[n]
  if not screen or win:screen() == screen then return end
  local affected = {
    [uuid(win:screen())] = true,
    [uuid(screen)] = true,
  }
  removeFromOrders(win:id())
  suppress(0.6)
  windowops.moveToScreen(win, screen, "move-to-monitor")
  applyAffected(affected)
  windowops.focus(win, "complete-move-to-monitor")
end

function M.focusMonitor(n)
  local screen = orderedScreens()[n]
  if not screen then return end
  local win = frontmostOnScreen(screen)
  if win then windowfocus.focus(win) end
  -- Mouse follows so summon targets the monitor you just focused.
  hs.mouse.absolutePosition(screen:frame().center)
end

local function windowLabel(win)
  local app = win:application()
  local name = app and app:name() or ""
  local title = win:title() or ""
  if title == "" or title == name then return name end
  return name .. " — " .. title
end

function M.cycleFocus(delta, mods)
  -- While an all-windows session is live (hyper tab), J/K steps that list
  -- instead of starting a monitor one.
  if cycle.isActive("all") then
    cycle.press({ key = "all", mods = mods, delta = delta })
    return
  end
  if cycle.isActive("monitor") then
    cycle.press({ key = "monitor", mods = mods, delta = delta })
    return
  end

  local screen = currentScreen()
  local n = 1
  for i, s in ipairs(orderedScreens()) do
    if uuid(s) == uuid(screen) then n = i end
  end
  cycle.press({
    key = "monitor",
    mods = mods,
    delta = delta,
    title = "Monitor " .. n,
    -- Managed windows keep their spatial slot order. Floating windows have no
    -- slot, so append them in recency order instead of omitting them.
    list = function()
      local wins = reconcile(screen)
      local seen = {}
      for _, w in ipairs(wins) do seen[w:id()] = true end
      local floatingWins = {}
      for _, w in ipairs(focusableOnScreen(screen)) do
        if not seen[w:id()] then floatingWins[#floatingWins + 1] = w end
      end
      for _, w in ipairs(recency.sort(floatingWins)) do wins[#wins + 1] = w end
      return wins
    end,
    label = windowLabel,
  })
end

function M.cycleFocusAll(delta, mods)
  if cycle.isActive("all") then
    cycle.press({ key = "all", mods = mods, delta = delta })
    return
  end

  local monitorOf = {}
  cycle.press({
    key = "all",
    mods = mods,
    delta = delta,
    title = "All windows",
    -- Built from the windowfilter's cache: hs.window.visibleWindows() does
    -- a full accessibility sweep and made every press pay for it.
    list = function()
      local idxOf = {}
      for i, s in ipairs(orderedScreens()) do idxOf[uuid(s)] = i end
      local wins = {}
      for _, w in ipairs(recency.visibleWindows()) do
        local ws = w:screen()
        local i = ws and idxOf[uuid(ws)]
        if i and w:isStandard() and not w:isMinimized()
            and not (w:application() and w:application():isHidden()) then
          wins[#wins + 1] = w
          monitorOf[w:id()] = i
        end
      end
      return recency.sort(wins)
    end,
    label = function(w) return "[" .. (monitorOf[w:id()] or "?") .. "] " .. windowLabel(w) end,
  })
end

-- Bring all of the focused app's windows to the monitor under the mouse.
function M.summon()
  local win = hs.window.focusedWindow()
  if not win then return end
  local target = hs.mouse.getCurrentScreen()
  local affected = {}
  suppress(0.6)
  for _, w in ipairs(win:application():allWindows()) do
    if w:isStandard() and not w:isMinimized() and w:screen() ~= target then
      affected[uuid(w:screen())] = true
      affected[uuid(target)] = true
      removeFromOrders(w:id())
      windowops.moveToScreen(w, target, "summon-app")
    end
  end
  applyAffected(affected)
  windowops.focus(win, "complete-summon-app")
end

-- Move all other apps' windows off the current monitor to the next one.
function M.pushAway()
  local win = hs.window.focusedWindow()
  if not win then return end
  local screens = orderedScreens()
  if #screens < 2 then
    -- Single monitor: hide the other apps instead (instant; hidden windows
    -- are already excluded from layouts and from hyper+J/K cycling).
    local myBundle = win:application():bundleID()
    local hidden = {}
    for _, w in ipairs(managedOnScreen(currentScreen())) do
      local app = w:application()
      if app and app:bundleID() ~= myBundle and not hidden[app:pid()] then
        hidden[app:pid()] = true
        windowops.hideApp(app, w, "push-away-single-monitor")
      end
    end
    apply(currentScreen())
    return
  end
  local screen = currentScreen()
  local target
  for i, s in ipairs(screens) do
    if s == screen then target = screens[(i % #screens) + 1] end
  end
  local affected = {}
  suppress(0.6)
  for _, w in ipairs(managedOnScreen(screen)) do
    if w:application():bundleID() ~= win:application():bundleID() then
      affected[uuid(screen)] = true
      affected[uuid(target)] = true
      removeFromOrders(w:id())
      windowops.moveToScreen(w, target, "push-away")
    end
  end
  applyAffected(affected)
end

function M.toggleFloat()
  local win = hs.window.focusedWindow()
  if not win then return end
  local nowFloating = floating.isFloating(win, manual)
  manual[win:id()] = not nowFloating
  if not nowFloating then removeFromOrders(win:id()) end
  apply(win:screen())
  notifyFloat()
end

-- ============================================================
-- Continuous enforcement
-- ============================================================

local wf, dragTap -- keep references or they get garbage collected

function M.start()
  local dragging = false

  wf = hs.window.filter.new(function(win)
    return win ~= nil and win:isStandard()
  end)

  -- Callbacks can receive nil for windows that vanished mid-event.
  wf:subscribe({ "windowCreated", "windowUnminimized", "windowUnhidden" }, function(win)
    if not win or floating.isFloating(win, manual) then return end
    apply(win:screen())
  end)

  wf:subscribe({ "windowDestroyed", "windowMinimized", "windowHidden" }, function(win)
    if not win then return end
    local affected = removeFromOrders(win:id())
    manual[win:id()] = nil
    applyAffected(affected)
  end)

  wf:subscribe("windowMoved", function(win)
    if not win then return end
    -- The filter emits after a pause in movement, even if the mouse button is
    -- still held. Mouse drags are finalized exclusively by leftMouseUp below.
    if dragging or suppressed() or floating.isFloating(win, manual) then return end
    dropReorder(win)
  end)

  wf:subscribe("windowFocused", function() notifyFloat() end)

  -- hs.window.filter coalesces windowMoved for a fixed 0.5s after a drag
  -- ends; snap on mouse-up instead so it feels instant. The windowMoved
  -- subscription stays as fallback for non-mouse moves (its late firing is
  -- absorbed by the suppress() from our apply).
  local types = hs.eventtap.event.types
  dragTap = hs.eventtap.new({ types.leftMouseDragged, types.leftMouseUp }, function(e)
    if e:getType() == types.leftMouseDragged then
      dragging = true
      return false
    end
    if dragging then
      dragging = false
      hs.timer.doAfter(0.05, function() -- let AX report the final frame
        local win = hs.window.focusedWindow()
        if not win or suppressed() or not isManaged(win) then return end
        dropReorder(win)
      end)
    end
    return false
  end)
  dragTap:start()

  applyAllAtStartup()
  notifySketchybar()
end

return M
