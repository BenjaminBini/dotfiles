-- Per-monitor layout engine. Each monitor optionally has a layout that its
-- managed windows continuously snap into (see CONTEXT.md for the language).

local layouts = require("layouts")
local dropzones = require("dropzones")
local floating = require("floating")
local cycle = require("cycle")
local recency = require("recency")
local toast = require("toast")
local windowfocus = require("windowfocus")
local windowanim = require("windowanim")
local windowops = require("windowops")
local stallprobe = require("stallprobe")
local wakeguard = require("wakeguard")

local M = {}

local SETTINGS_KEY = "wm.monitorLayouts"
local LEGACY_ORDER_SETTINGS_KEY = "wm.slotOrder"
local SLOT_STATE_SETTINGS_KEY = "wm.slotState"
local ORDER_SAVE_DELAY = 0.5

local layoutOf = hs.settings.get(SETTINGS_KEY) or {} -- screen UUID -> layout name
local storedSlotState = hs.settings.get(SLOT_STATE_SETTINGS_KEY) or {}
local order = storedSlotState.order or hs.settings.get(LEGACY_ORDER_SETTINGS_KEY) or {}
local splitOf = storedSlotState.split or {} -- screen UUID -> count in region 1
local manual = {}   -- window id -> forced float (true) / tile (false)

local orderSaveTimer
local orderGeneration, savedOrderGeneration = 0, 0
local shutdownFlushInstalled = false

local function slotStateSnapshot()
  local orderSnapshot = {}
  for screenID, ids in pairs(order) do
    orderSnapshot[screenID] = { table.unpack(ids) }
  end
  local splitSnapshot = {}
  for screenID, split in pairs(splitOf) do splitSnapshot[screenID] = split end
  return { order = orderSnapshot, split = splitSnapshot }
end

-- Hammerspoon dispatches timers and window callbacks serially on its Lua event
-- loop. A generation guard still protects the cancellation boundary: even if
-- an older callback has already been queued when stop() runs, it cannot write
-- after a newer mutation. The settings call receives an immutable snapshot.
local function flushOrder(expectedGeneration)
  if expectedGeneration and expectedGeneration ~= orderGeneration then return end
  if orderSaveTimer then orderSaveTimer:stop(); orderSaveTimer = nil end
  if savedOrderGeneration == orderGeneration then return end
  hs.settings.set(SLOT_STATE_SETTINGS_KEY, slotStateSnapshot())
  savedOrderGeneration = orderGeneration
end

local function saveOrder()
  orderGeneration = orderGeneration + 1
  if orderSaveTimer then orderSaveTimer:stop() end

  local generation = orderGeneration
  orderSaveTimer = hs.timer.doAfter(ORDER_SAVE_DELAY, function()
    if generation ~= orderGeneration then return end
    orderSaveTimer = nil
    flushOrder(generation)
  end)
end

local function installShutdownFlush()
  if shutdownFlushInstalled then return end
  shutdownFlushInstalled = true
  local previous = hs.shutdownCallback
  hs.shutdownCallback = function()
    flushOrder()
    dropzones.hide()
    if previous then previous() end
  end
end

-- windowMoved events are ignored per monitor while we set frames ourselves.
-- Per-monitor deadlines keep an animation on one display from swallowing a
-- real drag on another.
local suppressUntilByScreen = {}

local function suppress(screen, secs)
  if not screen then return end
  local screenID = screen:getUUID()
  local deadline = hs.timer.secondsSinceEpoch() + secs
  if deadline > (suppressUntilByScreen[screenID] or 0) then
    suppressUntilByScreen[screenID] = deadline
  end
end

local function suppressionDeadline(screen)
  return screen and (suppressUntilByScreen[screen:getUUID()] or 0) or 0
end

local function suppressed(screen)
  local now = hs.timer.secondsSinceEpoch()
  if screen then return now < suppressionDeadline(screen) end
  for _, deadline in pairs(suppressUntilByScreen) do
    if now < deadline then return true end
  end
  return false
end

local ANIM = 0.2 -- seconds; layout moves animate, everything else is instant
local DROP_ANIM = 0.18 -- native display-paced animation; instant on fallback

-- Left to right, then top to bottom for vertically aligned displays.
local function orderedScreens()
  local screens = hs.screen.allScreens()
  table.sort(screens, function(a, b)
    local af, bf = a:frame(), b:frame()
    if af.x ~= bf.x then return af.x < bf.x end
    return af.y < bf.y
  end)
  return screens
end

local function uuid(screen) return screen:getUUID() end
local function displayID(screen)
  return screen and screen.id and screen:id() or nil
end

local function isSplitLayout(name)
  return layouts.isSplit and layouts.isSplit(name) or false
end

local function currentScreen()
  local win = hs.window.focusedWindow()
  return win and win:screen() or hs.mouse.getCurrentScreen()
end

local function isManaged(win)
  return not floating.isFloating(win, manual)
end

local function shown(win, app)
  return not win:isMinimized() and not (app and app:isHidden())
end

local function keepManaged(win, app)
  return shown(win, app) and not floating.isFloating(win, manual)
end

local function keepVisible(win, app)
  return app ~= nil and shown(win, app)
end

-- Focus lists include every ordinary visible window, including windows that
-- float. Floating is a layout decision; it must not make a window unreachable
-- from keyboard focus navigation.
local function keepFocusable(win, app)
  return win:isStandard() and shown(win, app)
end

local function onScreen(screen, keep)
  local targetUUID = uuid(screen)
  local wins = {}
  for _, win in ipairs(recency.visibleWindows()) do
    local ws = win:screen()
    if ws and uuid(ws) == targetUUID and keep(win, win:application()) then
      wins[#wins + 1] = win
    end
  end
  return wins
end

-- Listing a screen's managed windows reads every window on every screen
-- through accessibility. A pass that applies several screens shares one
-- sweep: nothing inside it changes which windows are managed or where.
local sweep -- { managed = screen UUID -> windows }, alive inside withSweep

local function withSweep(fn)
  if sweep then return fn() end
  sweep = {}
  local ok, err = pcall(fn)
  sweep = nil
  if not ok then error(err, 0) end
end

local function managedByScreen()
  local byScreen = {}
  for _, win in ipairs(recency.visibleWindows()) do
    local ws = win:screen()
    if ws and keepManaged(win, win:application()) then
      local id = uuid(ws)
      byScreen[id] = byScreen[id] or {}
      byScreen[id][#byScreen[id] + 1] = win
    end
  end
  return byScreen
end

local function managedOnScreen(screen)
  if not sweep then return onScreen(screen, keepManaged) end
  sweep.managed = sweep.managed or managedByScreen()
  return sweep.managed[uuid(screen)] or {}
end

local function visibleOnScreen(screen) return onScreen(screen, keepVisible) end
local function focusableOnScreen(screen) return onScreen(screen, keepFocusable) end

local function removeFromOrders(id)
  local affected = {}
  local changed = false
  for screenUUID, list in pairs(order) do
    for i = #list, 1, -1 do
      if list[i] == id then
        local split = splitOf[screenUUID]
        if split and i <= split then splitOf[screenUUID] = math.max(0, split - 1) end
        table.remove(list, i)
        affected[screenUUID] = true
        changed = true
      end
    end
  end
  if changed then saveOrder() end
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
  local previous = order[id] or {}
  local live = managedOnScreen(screen)
  local wins = slotOrder(previous, live)

  local list = {}
  for i, w in ipairs(wins) do list[i] = w:id() end
  local changed = #previous ~= #list
  if not changed then
    for i, windowID in ipairs(list) do
      if previous[i] ~= windowID then changed = true; break end
    end
  end
  local name = layoutOf[id]
  local previousSplit = splitOf[id]
  local nextSplit
  if isSplitLayout(name) then
    if previousSplit == nil then
      -- First activation/migration balances once.
      nextSplit = math.ceil(#list / 2)
    else
      local liveByID = {}
      for _, win in ipairs(live) do liveByID[win:id()] = true end
      nextSplit = 0
      for i = 1, math.min(previousSplit, #previous) do
        if liveByID[previous[i]] then nextSplit = nextSplit + 1 end
      end
      -- With two empty regions, the first newcomer materializes region 1;
      -- subsequent newcomers append to region 2 without moving it.
      if #previous == 0 and #list > 0 then nextSplit = 1 end
      nextSplit = math.max(0, math.min(nextSplit, #list))
    end
  end
  if previousSplit ~= nextSplit then changed = true end

  if changed then
    order[id] = list
    splitOf[id] = nextSplit
    saveOrder()
  end
  return wins
end

-- The authoritative focus list for a monitor: managed windows in slot order,
-- followed by floating windows in focus-recency order. Monitor focus and J/K
-- both consume this list so they cannot disagree about which window is first.
local function focusOrderOnScreen(screen)
  local wins = reconcile(screen)
  local seen = {}
  for _, win in ipairs(wins) do seen[win:id()] = true end

  local floatingWins = {}
  for _, win in ipairs(focusableOnScreen(screen)) do
    if not seen[win:id()] then floatingWins[#floatingWins + 1] = win end
  end
  for _, win in ipairs(recency.sort(floatingWins)) do wins[#wins + 1] = win end
  return wins
end

local function closeTo(a, b)
  return math.abs(a.x - b.x) <= 1 and math.abs(a.y - b.y) <= 1
      and math.abs(a.w - b.w) <= 1 and math.abs(a.h - b.h) <= 1
end

-- Index of the rect in rects[first..last] whose centre is nearest to point.
local function nearestCentre(rects, point, first, last)
  local best, bestDistance = first, math.huge
  for i = first, last do
    local rect = rects[i]
    local dx = point.x - (rect.x + rect.w / 2)
    local dy = point.y - (rect.y + rect.h / 2)
    local distance = dx * dx + dy * dy
    if distance < bestDistance then best, bestDistance = i, distance end
  end
  return best
end

local function framesFor(screen, name, count)
  local sf = layouts.usableFrame(screen)
  if isSplitLayout(name) then
    local split = math.max(0, math.min(splitOf[uuid(screen)] or 0, count))
    return layouts.splitFrames(name, sf, split, count - split)
  end
  return layouts.frames(name, sf, count)
end

local function updateDropZones(screen, name, count)
  local zones = {}
  if isSplitLayout(name) then
    local split = math.max(0, math.min(splitOf[uuid(screen)] or 0, count))
    local counts = { split, count - split }
    local labels = name == "2-cols"
        and { "DROP LEFT", "DROP RIGHT" }
        or { "DROP TOP", "DROP BOTTOM" }
    for i, region in ipairs(layouts.regions(name, layouts.usableFrame(screen))) do
      if counts[i] == 0 then
        zones[#zones + 1] = {
          x = region.x,
          y = region.y,
          w = region.w,
          h = region.h,
          label = labels[i],
        }
      end
    end
  end
  dropzones.set(uuid(screen), zones)
end

-- Frame enforcement is safe to run from window-filter callbacks. Cross-app
-- raises are not: AXRaise is documented as non-focusing, but some
-- applications treat it as activation. Only explicit layout commands may
-- therefore reorder overlapping windows.
local function apply(screen, options)
  options = options or {}
  local animationDuration = options.duration or ANIM
  local name = layoutOf[uuid(screen)]
  local wins = reconcile(screen)
  updateDropZones(screen, name, #wins)
  if not name or #wins == 0 then return end

  local frames = framesFor(screen, name, #wins)
  local frameChanges = {}
  for i, win in ipairs(wins) do
    local cur, f = win:frame(), frames[i]
    if not closeTo(cur, f) then
      frameChanges[#frameChanges + 1] = { win = win, frame = f, before = cur }
    end
  end

  if #frameChanges > 0 then
    -- Must outlive the animation plus the windowfilter's ~0.5s move-coalescing,
    -- or the animation's own windowMoved re-triggers enforcement in a loop.
    suppress(screen, animationDuration + 1.0)
    if options.nativeAnimation then
      if options.nativeBatch then
        for _, change in ipairs(frameChanges) do
          options.nativeBatch[#options.nativeBatch + 1] = change
        end
      else
        windowanim.apply(
          frameChanges, animationDuration, "enforce-layout", displayID(screen))
      end
    else
      for _, change in ipairs(frameChanges) do
        windowops.setFrame(
          change.win, change.frame, animationDuration, "enforce-layout", change.before)
      end
    end
  end

  if options.reorderOverlapping and (name == "stacked" or name == "maxed") then
    -- Establish slot order directly, back to front. The final slot is already
    -- behind every window raised after it, so N - 1 raises are sufficient.
    for i = #wins - 1, 1, -1 do
      windowops.raise(wins[i], "enforce-overlapping-layout")
    end
  end
end

local function applyAllAtStartup()
  withSweep(function()
    for _, screen in ipairs(orderedScreens()) do apply(screen) end
  end)
end

local function applyAffected(screenUUIDs, options)
  local nativeBatch
  local applyOptions = options
  if options and options.nativeAnimation then
    nativeBatch = {}
    applyOptions = {}
    for key, value in pairs(options) do applyOptions[key] = value end
    applyOptions.nativeBatch = nativeBatch
  end

  withSweep(function()
    for _, screen in ipairs(orderedScreens()) do
      if screenUUIDs[uuid(screen)] then apply(screen, applyOptions) end
    end
  end)
  if nativeBatch and #nativeBatch > 0 then
    local animationScreen = options.animationScreen or currentScreen()
    windowanim.apply(
      nativeBatch,
      options.duration or ANIM,
      "enforce-layout",
      displayID(animationScreen))
  end
end

local function nearestRegion(regions, point)
  for i, region in ipairs(regions) do
    if point.x >= region.x and point.x <= region.x + region.w
        and point.y >= region.y and point.y <= region.y + region.h then
      return i
    end
  end
  return nearestCentre(regions, point, 1, #regions)
end

-- A dragged window takes the slot it was dropped on. In a split layout only
-- that window may cross the durable region boundary.
local function dropReorder(win)
  local screen = win:screen()
  local screenID = uuid(screen)
  local name = layoutOf[screenID]
  local before = table.concat(order[screenID] or {}, ",") .. "|" .. tostring(splitOf[screenID])
  local affected = removeFromOrders(win:id())
  affected[screenID] = true

  if name then
    reconcile(screen) -- re-appends the dragged window
    local list = order[screenID]
    local split = splitOf[screenID]
    for i = #list, 1, -1 do
      if list[i] == win:id() then
        if split and i <= split then split = split - 1 end
        table.remove(list, i)
      end
    end

    local cur = win:frame()
    local c = cur.center
    local frames, firstCandidate, lastCandidate
    if isSplitLayout(name) then
      local region = nearestRegion(layouts.regions(name, layouts.usableFrame(screen)), c)
      split = split or 0
      local firstCount = split + (region == 1 and 1 or 0)
      local secondCount = #list - split + (region == 2 and 1 or 0)
      frames = layouts.splitFrames(name, layouts.usableFrame(screen), firstCount, secondCount)
      firstCandidate = region == 1 and 1 or (firstCount + 1)
      lastCandidate = region == 1 and firstCount or (firstCount + secondCount)
      if region == 1 then split = firstCount end
    else
      frames = layouts.frames(name, layouts.usableFrame(screen), #list + 1)
      firstCandidate, lastCandidate = 1, #frames
    end

    local best = nearestCentre(frames, c, firstCandidate, lastCandidate)
    table.insert(list, best, win:id())
    splitOf[screenID] = isSplitLayout(name) and split or nil
    saveOrder()

    -- Same order and already in its slot: nothing to do. Skipping enforcement
    -- avoids unnecessary frame work on every mouse-up.
    local f = frames[best]
    local after = table.concat(list, ",") .. "|" .. tostring(splitOf[screenID])
    if after == before and closeTo(cur, f) then return end
  end
  applyAffected(affected, {
    duration = DROP_ANIM,
    nativeAnimation = true,
    animationScreen = screen,
  })
end

-- ============================================================
-- Commands
-- ============================================================

-- Tells SketchyBar each display's layout, keyed by SketchyBar's own
-- arrangement id (mapped via display UUID), e.g. LAYOUT_2=grid.
local SKETCHYBAR = "/opt/homebrew/bin/sketchybar"

local function triggerLayoutChange(displays)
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

-- Asynchronous: a hung SketchyBar must not block the main thread, which
-- would stall every keystroke through the hyperkey tap.
local function notifySketchybar()
  local task = hs.task.new(SKETCHYBAR, function(exitCode, out)
    if exitCode ~= 0 then
      hs.printf("wm: sketchybar --query displays exited %d", exitCode)
      return
    end
    local ok, displays = pcall(hs.json.decode, out or "")
    if not ok or type(displays) ~= "table" then
      hs.printf("wm: sketchybar --query displays returned unreadable JSON")
      return
    end
    triggerLayoutChange(displays)
  end, { "--query", "displays" })
  if not task or not task:start() then hs.printf("wm: cannot start %s", SKETCHYBAR) end
end

-- Tells SketchyBar whether the focused window floats: FLOAT=float|tile|none.
-- Most focus changes keep the state, so an unchanged one is not sent again;
-- force resends it for a bar that has just started and knows nothing.
local lastFloatState

local function notifyFloat(force)
  local win = hs.window.focusedWindow()
  local state = "none"
  if win then state = floating.isFloating(win, manual) and "float" or "tile" end
  if state == lastFloatState and not force then return end
  lastFloatState = state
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
      split = splitOf[uuid(screen)],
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
  notifyFloat(true)
end

function M.setLayout(name)
  local screen = currentScreen()
  local screenID = uuid(screen)
  layoutOf[screenID] = name
  hs.settings.set(SETTINGS_KEY, layoutOf)
  notifySketchybar()

  if name then reconcile(screen) end
  local win = hs.window.focusedWindow()
  if win and win:screen() == screen and isManaged(win) then
    if name then -- promote the focused window to main (slot 1)
      removeFromOrders(win:id())
      -- The window filter can lag behind focus and leave the list unset.
      order[screenID] = order[screenID] or {}
      table.insert(order[screenID], 1, win:id())
      saveOrder()
    else
      windowops.raise(win, "disable-layout")
    end
  end
  if isSplitLayout(name) then
    -- Explicit activation is the only automatic rebalance.
    splitOf[screenID] = math.ceil(#(order[screenID] or {}) / 2)
    saveOrder()
  elseif splitOf[screenID] ~= nil then
    splitOf[screenID] = nil
    saveOrder()
  end
  apply(screen, { reorderOverlapping = true })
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

function M.moveSlot(delta)
  local win = hs.window.focusedWindow()
  if not win then return end
  local screen = win:screen()
  reconcile(screen)
  local list = order[uuid(screen)] or {}
  for i, id in ipairs(list) do
    if id == win:id() then
      local j = ((i - 1 + delta) % #list) + 1
      list[i], list[j] = list[j], list[i]
      saveOrder()
      apply(screen, { reorderOverlapping = true })
      return
    end
  end
end

-- Directional slot move: swap the focused window with the managed neighbour in
-- that direction. Layouts that stack windows on top of each other (stacked,
-- maxed) have no neighbour in any direction, so nothing moves.
local neighbourLookup = {
  west = "windowsToWest",
  east = "windowsToEast",
  north = "windowsToNorth",
  south = "windowsToSouth",
}

function M.moveDir(dir)
  local lookup = neighbourLookup[dir]
  if not lookup then return end
  local win = hs.window.focusedWindow()
  if not win then return end

  local screen = win:screen()
  local wins = reconcile(screen)
  local candidates = {}
  for _, w in ipairs(wins) do
    if w:id() ~= win:id() then candidates[#candidates + 1] = w end
  end
  -- strict = only windows fully in that direction, so a grid neighbour one row
  -- over is not treated as being to the left.
  local found = win[lookup](win, candidates, false, true)
  local target = found and found[1]
  if not target then return end

  local list = order[uuid(screen)] or {}
  local i, j
  for k, id in ipairs(list) do
    if id == win:id() then i = k elseif id == target:id() then j = k end
  end
  if not (i and j) then return end
  list[i], list[j] = list[j], list[i]
  saveOrder()
  apply(screen, { reorderOverlapping = true })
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
  suppress(win:screen(), 0.6)
  suppress(screen, 0.6)
  windowops.moveToScreen(win, screen, "move-to-monitor")
  applyAffected(affected)
  windowfocus.focus(win, { reason = "move-to-monitor" })
end

function M.focusMonitor(n)
  local screen = orderedScreens()[n]
  if not screen then return end
  local win = focusOrderOnScreen(screen)[1]
  if win then windowfocus.focus(win, { reason = "focus-monitor" }) end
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
    reason = "cycle-monitor",
    mods = mods,
    delta = delta,
    title = "Monitor " .. n,
    list = function() return focusOrderOnScreen(screen) end,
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
    reason = "cycle-all",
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

-- Windows of the focused app only, minimized ones included.
function M.cycleApp(delta, mods)
  local front = hs.application.frontmostApplication()
  if not front then return end
  cycle.press({
    key = "app-windows",
    reason = "cycle-app-windows",
    mods = mods,
    delta = delta,
    title = front:name() or "App",
    list = function()
      local wins = {}
      for _, w in ipairs(front:allWindows()) do
        if w:isStandard() then wins[#wins + 1] = w end
      end
      return recency.sort(wins)
    end,
    label = function(w)
      local t = w:title()
      if t == "" then t = front:name() or "" end
      return w:isMinimized() and (t .. " (minimized)") or t
    end,
  })
end

-- Bring all of the focused app's windows to the monitor under the mouse.
function M.summon()
  local win = hs.window.focusedWindow()
  if not win then return end
  local target = hs.mouse.getCurrentScreen()
  local affected = {}
  for _, w in ipairs(win:application():allWindows()) do
    if w:isStandard() and not w:isMinimized() and w:screen() ~= target then
      affected[uuid(w:screen())] = true
      affected[uuid(target)] = true
      removeFromOrders(w:id())
      suppress(w:screen(), 0.6)
      suppress(target, 0.6)
      windowops.moveToScreen(w, target, "summon-app")
    end
  end
  applyAffected(affected)
  windowfocus.focus(win, { reason = "summon-app" })
end

-- Move all other apps' windows off the current monitor to the next one.
function M.pushAway()
  local win = hs.window.focusedWindow()
  if not win then return end
  local screens = orderedScreens()
  local screen = currentScreen()
  local myApp = win:application()
  local myPID = myApp:pid()
  if #screens < 2 then
    -- Single monitor: hide the other apps instead (instant; hidden windows
    -- are already excluded from layouts and from hyper+J/K cycling).
    local hidden = {}
    local managedChanged = false
    for _, w in ipairs(visibleOnScreen(screen)) do
      local app = w:application()
      if app:pid() ~= myPID then
        if isManaged(w) then managedChanged = true end
        local appID = app:pid()
        if not hidden[appID] then
          hidden[appID] = true
          windowops.hideApp(app, w, "push-away-single-monitor")
        end
      end
    end
    if managedChanged then apply(screen) end
    return
  end
  local target
  for i, s in ipairs(screens) do
    if s == screen then target = screens[(i % #screens) + 1] end
  end
  local affected = {}
  local toMove = {}
  for _, w in ipairs(visibleOnScreen(screen)) do
    if w:application():pid() ~= myPID then
      toMove[#toMove + 1] = w
      if isManaged(w) then
        affected[uuid(screen)] = true
        affected[uuid(target)] = true
        removeFromOrders(w:id())
      end
    end
  end
  if next(affected) then
    suppress(screen, 0.6)
    suppress(target, 0.6)
  end
  for _, w in ipairs(toMove) do
    windowops.moveToScreen(w, target, "push-away")
  end
  applyAffected(affected)
end

function M.toggleFloat()
  local win = hs.window.focusedWindow()
  if not win or (floating.canToggle and not floating.canToggle(win)) then return end
  local nowFloating = floating.isFloating(win, manual)
  manual[win:id()] = not nowFloating
  if not nowFloating then removeFromOrders(win:id()) end
  apply(win:screen())
  notifyFloat()
end

-- ============================================================
-- Continuous enforcement
-- ============================================================

local wf, dragTap, screenWatcher, screenSettleTimer -- retained by this module
local screenRefreshGeneration = 0
local screenRefreshPending = false
local dragging = false
local draggedWindow, draggedWindowID
local pendingDropFinishes = {}

-- A timer nothing references can be collected before it fires, which would
-- drop a reorder silently; each one is held here until it has run.
local dropTimers = {}

local function later(delay, fn)
  local timer
  timer = hs.timer.doAfter(delay, function()
    if timer then dropTimers[timer] = nil end
    fn()
  end)
  if timer then dropTimers[timer] = true end
end

local function refreshScreens(generation)
  if generation ~= screenRefreshGeneration then return end
  screenSettleTimer = nil
  if dragging or wakeguard.quiet() then
    screenRefreshPending = true
    return
  end
  screenRefreshPending = false
  dropzones.hide()

  local connected = {}
  withSweep(function()
    for _, screen in ipairs(orderedScreens()) do
      connected[uuid(screen)] = true
      apply(screen)
    end
  end)
  for screenID in pairs(suppressUntilByScreen) do
    if not connected[screenID] then suppressUntilByScreen[screenID] = nil end
  end
  notifySketchybar()
end

local function scheduleScreenRefresh()
  screenRefreshPending = true
  screenRefreshGeneration = screenRefreshGeneration + 1
  if screenSettleTimer then screenSettleTimer:stop() end
  local generation = screenRefreshGeneration
  screenSettleTimer = hs.timer.doAfter(0.3, stallprobe.wrap("wm.refreshScreens", function()
    refreshScreens(generation)
  end))
end

function M.start()
  installShutdownFlush()
  dragging = false
  draggedWindow, draggedWindowID = nil, nil
  pendingDropFinishes = {}
  dropTimers = {}

  wf = hs.window.filter.new(true)

  -- Callbacks can receive nil for windows that vanished mid-event.
  wf:subscribe({ "windowCreated", "windowUnminimized", "windowUnhidden" }, stallprobe.wrap("wm.windowAdded", function(win)
    -- During a wake the settle refresh re-applies every monitor.
    if not win or wakeguard.quiet() or floating.isFloating(win, manual) then return end
    apply(win:screen())
  end))

  wf:subscribe({ "windowDestroyed", "windowMinimized", "windowHidden" }, stallprobe.wrap("wm.windowRemoved", function(win)
    if not win then return end
    local affected = removeFromOrders(win:id())
    manual[win:id()] = nil
    applyAffected(affected)
  end))

  wf:subscribe("windowMoved", stallprobe.wrap("wm.windowMoved", function(win)
    -- Moves during a wake come from displays reconnecting, not from the user.
    if not win or wakeguard.quiet() then return end
    -- The filter emits after a pause in movement, even if the mouse button is
    -- still held. Mouse drags are finalized exclusively by leftMouseUp below.
    if dragging or suppressed(win:screen()) or floating.isFloating(win, manual) then return end
    dropReorder(win)
  end))

  wf:subscribe("windowFocused", stallprobe.wrap("wm.windowFocused", function() notifyFloat() end))

  -- hs.window.filter coalesces windowMoved for a fixed 0.5s after a drag
  -- ends; snap on mouse-up instead so it feels instant. The windowMoved
  -- subscription stays as fallback for non-mouse moves (its late firing is
  -- absorbed by the suppress() from our apply).
  local types = hs.eventtap.event.types
  local onMouse = stallprobe.wrap("wm.dragTap", function(e)
    if e:getType() == types.leftMouseDragged then
      if not dragging then
        local win = hs.window.focusedWindow()
        local ok, id = pcall(function() return win and win:id() end)
        draggedWindow = ok and id and win or nil
        draggedWindowID = ok and id or nil
      end
      dragging = true
      return false
    end
    if dragging then
      dragging = false
      local droppedWindow = draggedWindow
      local droppedWindowID = draggedWindowID
      draggedWindow, draggedWindowID = nil, nil
      local function finishDrop()
        if dragging then
          pendingDropFinishes[#pendingDropFinishes + 1] = finishDrop
          return
        end

        -- The captured userdata can become invalid while suppression keeps a
        -- drop pending. Resolve that exact window ID from the current visible
        -- set so a destroyed/minimized window is skipped without touching
        -- stale accessibility methods or falling back to current focus.
        local ok, liveWindow, screen = pcall(function()
          if not droppedWindow or not droppedWindowID then return nil end
          local candidates = recency.visibleWindows()
          for _, candidate in ipairs(candidates) do
            if candidate:id() == droppedWindowID then
              if not isManaged(candidate) then return nil end
              return candidate, candidate:screen()
            end
          end
        end)
        if not ok or not liveWindow or not screen then return end
        local deadline = suppressionDeadline(screen)
        local now = hs.timer.secondsSinceEpoch()
        if now < deadline then
          later(deadline - now + 0.01, finishDrop)
          return
        end
        dropReorder(liveWindow)
      end
      later(0.05, stallprobe.wrap("wm.finishDrop", finishDrop)) -- let AX report the final frame

      local pending = pendingDropFinishes
      pendingDropFinishes = {}
      for _, pendingFinish in ipairs(pending) do
        later(0.05, pendingFinish)
      end
      if screenRefreshPending then scheduleScreenRefresh() end
    end
    return false
  end)
  -- A drag sends an event per pointer move, and only the first one of a
  -- gesture carries anything new; the rest return before the timed handler.
  dragTap = hs.eventtap.new({ types.leftMouseDragged, types.leftMouseUp }, function(e)
    if dragging and e:getType() == types.leftMouseDragged then return false end
    return onMouse(e)
  end)
  dragTap:start()

  if hs.screen.watcher and hs.screen.watcher.new then
    screenWatcher = hs.screen.watcher.new(scheduleScreenRefresh)
    screenWatcher:start()
  end
  wakeguard.onSettled(scheduleScreenRefresh)

  applyAllAtStartup()
  notifySketchybar()
end

return M
