-- Publishes the window list SketchyBar's strip draws: one record per visible
-- window written to a cache file, then the hs_windows_changed trigger.
-- The consumer is sketchybar/helpers/spaces/windows.lua, and the record shape
-- (id, app, display, focused) is a contract between the two — change one side
-- and you must change the other.

local iconflash = require("iconflash")

local M = {}

local STATE_PATH = os.getenv("HOME") .. "/.cache/sketchybar-windows.json"
local SKETCHYBAR = "/opt/homebrew/bin/sketchybar"
local COALESCE = 0.2  -- window events arrive in bursts; publish once per burst
local SETTLE = 0.6    -- accessibility reports a new space's windows a beat late

local publishTimer, settleTimer, spacesWatcher, screenWatcher
local lastPayload
local schedule -- defined below; publish defers back onto it

-- Only what the strip can draw: standard windows of visible apps on the
-- current space. Sorted by id so items append in a stable order.
--
-- Every field here costs accessibility calls across all windows, so the walk
-- carries only what the strip reads. visibleWindows() is already "not
-- minimized, and the app is not hidden", which leaves standard-and-on-a-screen
-- as the whole filter.
local function records()
  local focused = hs.window.focusedWindow()
  local focusedId = focused and focused:id()

  local wins = {}
  for _, win in ipairs(hs.window.visibleWindows()) do
    local app = win:application()
    local screen = win:screen()
    if win:isStandard() and screen and app then
      wins[#wins + 1] = {
        id = tostring(win:id()),
        app = app:name() or "",
        -- SketchyBar maps this to an arrangement id via --query displays.
        display = tostring(screen:id()),
        focused = win:id() == focusedId,
      }
    end
  end

  table.sort(wins, function(a, b) return tonumber(a.id) < tonumber(b.id) end)
  return wins
end

-- Written through a temp file: the strip reads with `cat`, and a half-written
-- file would parse as no windows at all and blank the bar for a frame.
local function write(payload)
  local temp = STATE_PATH .. ".tmp"
  local file = io.open(temp, "w")
  if not file then
    hs.printf("sbwindows: cannot write %s", temp)
    return false
  end
  file:write(payload)
  file:close()
  return os.rename(temp, STATE_PATH)
end

local function publish()
  -- The window walk costs ~50ms of accessibility calls on the main thread,
  -- which the icon flash animating alongside it would pay for in dropped
  -- frames. A focus is what triggers both, so wait the flash out.
  if iconflash.isAnimating() then return schedule() end

  local wins = records()
  -- hs.json.encode turns an empty Lua table into an object, not an array.
  local payload = #wins > 0 and hs.json.encode(wins) or "[]"
  if payload == lastPayload then return end
  if not write(payload) then return end

  lastPayload = payload
  hs.task.new(SKETCHYBAR, nil, { "--trigger", "hs_windows_changed" }):start()
end

function schedule()
  if publishTimer then publishTimer:stop() end
  publishTimer = hs.timer.doAfter(COALESCE, publish)
end

local function scheduleThroughSettle()
  schedule()
  if settleTimer then settleTimer:stop() end
  settleTimer = hs.timer.doAfter(SETTLE, publish)
end

-- Re-publishes from scratch: use after anything that can desync the strip
-- without emitting window events of its own.
function M.refresh()
  lastPayload = nil
  publish()
end

function M.start()
  local wf = hs.window.filter.default
  wf:subscribe({
    hs.window.filter.windowCreated,
    hs.window.filter.windowDestroyed,
    hs.window.filter.windowFocused,
    hs.window.filter.windowUnfocused,
    hs.window.filter.windowMinimized,
    hs.window.filter.windowUnminimized,
    hs.window.filter.windowHidden,
    hs.window.filter.windowUnhidden,
    hs.window.filter.windowTitleChanged,
    hs.window.filter.windowMoved,
  }, schedule)

  -- A space switch replaces the visible windows without emitting one window
  -- event, and a display change renumbers what `display` means.
  spacesWatcher = hs.spaces.watcher.new(scheduleThroughSettle)
  spacesWatcher:start()
  screenWatcher = hs.screen.watcher.new(scheduleThroughSettle)
  screenWatcher:start()

  M.refresh()
end

return M
