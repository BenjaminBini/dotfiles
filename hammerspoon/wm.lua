-- Per-monitor layout engine. Each monitor optionally has a layout that its
-- managed windows continuously snap into (see CONTEXT.md for the language).

local layouts = require("layouts")
local floating = require("floating")
local cycle = require("cycle")
local recency = require("recency")
local toast = require("toast")
local vmon = require("vmonitor")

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

local function isSingleScreen() return #hs.screen.allScreens() == 1 end

-- Layouts are stored per monitor — and per Space when Spaces stand in for
-- monitors on a single physical screen (see vmonitor.lua).
local function layoutKey(screen)
  if isSingleScreen() then
    return uuid(screen) .. "/" .. vmon.currentIndex(screen)
  end
  return uuid(screen)
end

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

local function removeFromOrders(id)
  for _, list in pairs(order) do
    for i = #list, 1, -1 do
      if list[i] == id then table.remove(list, i) end
    end
  end
end

-- Sync a screen's slot list with reality: drop dead ids, append newcomers.
-- Returns the windows in slot order.
local function reconcile(screen)
  local id = uuid(screen)
  local live, byId = managedOnScreen(screen), {}
  for _, w in ipairs(live) do byId[w:id()] = w end

  local wins, seen = {}, {}
  for _, wid in ipairs(order[id] or {}) do
    if byId[wid] and not seen[wid] then
      seen[wid] = true
      wins[#wins + 1] = byId[wid]
    end
  end
  table.sort(live, function(a, b) return a:id() < b:id() end)
  for _, w in ipairs(live) do
    if not seen[w:id()] then wins[#wins + 1] = w end
  end

  local list = {}
  for i, w in ipairs(wins) do list[i] = w:id() end
  order[id] = list
  return wins
end

local function apply(screen)
  local name = layoutOf[layoutKey(screen)]
  local wins = reconcile(screen)
  if not name or #wins == 0 then return end

  local frames = layouts.frames(name, layouts.usableFrame(screen), #wins)
  -- Must outlive the animation plus the windowfilter's ~0.5s move-coalescing,
  -- or the animation's own windowMoved re-triggers enforcement in a loop.
  suppress(ANIM + 1.0)
  for i, win in ipairs(wins) do
    -- Skip no-op writes: setFrame emits windowMoved, and re-applying frames
    -- that are already correct would keep the enforcement loop feeding itself.
    local cur, f = win:frame(), frames[i]
    if math.abs(cur.x - f.x) > 1 or math.abs(cur.y - f.y) > 1
        or math.abs(cur.w - f.w) > 1 or math.abs(cur.h - f.h) > 1 then
      win:setFrame(f, ANIM) -- animate layout moves; everything else stays instant
    end
  end
  if name == "stacked" or name == "maxed" then
    for i = #wins, 1, -1 do wins[i]:raise() end
  end
end

local function applyAll()
  for _, screen in ipairs(orderedScreens()) do apply(screen) end
end

-- A dragged window takes the slot it was dropped on.
local function dropReorder(win)
  local screen = win:screen()
  local name = layoutOf[layoutKey(screen)]
  local before = table.concat(order[uuid(screen)] or {}, ",")
  removeFromOrders(win:id())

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

    -- Same order and already in its slot: nothing to do. Skipping applyAll
    -- avoids z-order churn from stacked/maxed's raise on every mouse-up.
    local f = frames[best]
    if table.concat(list, ",") == before
        and math.abs(cur.x - f.x) <= 1 and math.abs(cur.y - f.y) <= 1
        and math.abs(cur.w - f.w) <= 1 and math.abs(cur.h - f.h) <= 1 then
      return
    end
  end
  applyAll() -- the source screen (if different) needs compacting too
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
      args[#args + 1] = string.format("LAYOUT_%d=%s", arr, layoutOf[layoutKey(screen)] or "none")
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

-- Called by the sketchybar item on its init to pull the current state.
M.sketchybarSync = function()
  notifySketchybar()
  notifyFloat()
end

function M.setLayout(name)
  local screen = currentScreen()
  layoutOf[layoutKey(screen)] = name
  hs.settings.set(SETTINGS_KEY, layoutOf)
  notifySketchybar()

  local win = hs.window.focusedWindow()
  if win and win:screen() == screen and isManaged(win) then
    if name then -- promote the focused window to main (slot 1)
      reconcile(screen)
      removeFromOrders(win:id())
      table.insert(order[uuid(screen)], 1, win:id())
    else
      win:raise()
    end
  end
  apply(screen)
  toast.show("Layout: " .. (name or "none"), screen)
end

function M.cycleLayout()
  local cur = layoutOf[layoutKey(currentScreen())]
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

  if isSingleScreen() then -- monitor N = Space N; the window travels with us
    local screen = hs.screen.mainScreen()
    removeFromOrders(win:id())
    suppress(3) -- covers the synthetic title-bar drag across the space switch
    vmon.moveWindow(win, screen, n, function()
      hs.timer.doAfter(0.3, function() apply(screen) end)
    end)
    return
  end

  local screen = orderedScreens()[n]
  if not screen or win:screen() == screen then return end
  removeFromOrders(win:id())
  suppress(0.6)
  win:moveToScreen(screen)
  applyAll()
  win:focus()
end

function M.focusMonitor(n)
  if isSingleScreen() then -- monitor N = Space N
    local screen = hs.screen.mainScreen()
    vmon.switchTo(screen, n, function()
      local wins = reconcile(screen)
      if wins[1] then wins[1]:focus() end
    end)
    return
  end

  local screen = orderedScreens()[n]
  if not screen then return end
  local wins = reconcile(screen)
  if wins[1] then wins[1]:focus() end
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
  if isSingleScreen() then
    n = vmon.currentIndex(screen)
  else
    for i, s in ipairs(orderedScreens()) do
      if uuid(s) == uuid(screen) then n = i end
    end
  end
  cycle.press({
    key = "monitor",
    mods = mods,
    delta = delta,
    title = "Monitor " .. n,
    -- Slot order, deliberately not recency: J/K stays a spatial walk.
    list = function() return reconcile(screen) end,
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
        if i and not floating.isFloating(w, manual) then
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
  suppress(0.6)
  for _, w in ipairs(win:application():allWindows()) do
    if w:isStandard() and not w:isMinimized() and w:screen() ~= target then
      removeFromOrders(w:id())
      w:moveToScreen(target)
    end
  end
  applyAll()
  win:focus()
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
        app:hide()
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
  suppress(0.6)
  for _, w in ipairs(managedOnScreen(screen)) do
    if w:application():bundleID() ~= win:application():bundleID() then
      removeFromOrders(w:id())
      w:moveToScreen(target)
    end
  end
  applyAll()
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

local wf, spaceWatcher, dragTap -- keep references or they get garbage collected

function M.start()
  -- Each Space has its own layout on a single screen: re-enforce on switch.
  spaceWatcher = hs.spaces.watcher.new(function()
    applyAll()
    notifySketchybar()
  end)
  spaceWatcher:start()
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
    removeFromOrders(win:id())
    manual[win:id()] = nil
    applyAll() -- the window object may no longer know its screen
  end)

  wf:subscribe("windowMoved", function(win) -- fires once, after a drag/resize ends
    if not win then return end
    if suppressed() or floating.isFloating(win, manual) then return end
    dropReorder(win)
  end)

  wf:subscribe("windowFocused", function() notifyFloat() end)

  -- hs.window.filter coalesces windowMoved for a fixed 0.5s after a drag
  -- ends; snap on mouse-up instead so it feels instant. The windowMoved
  -- subscription stays as fallback for non-mouse moves (its late firing is
  -- absorbed by the suppress() from our apply).
  local dragging = false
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

  applyAll()
  notifySketchybar()
end

return M
