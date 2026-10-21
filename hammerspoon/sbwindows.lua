-- Publishes the window list SketchyBar's strip draws: one record per visible
-- window written to a cache file, then the hs_windows_changed trigger.
-- The consumer is sketchybar/helpers/spaces/windows.lua, and the record shape
-- (id, app, display, focused) is a contract between the two — change one side
-- and you must change the other.

local stallprobe = require("stallprobe")

local M = {}

local STATE_PATH = os.getenv("HOME") .. "/.cache/sketchybar-windows.json"
local SKETCHYBAR = "/opt/homebrew/bin/sketchybar"
local COALESCE = 0.2  -- window events arrive in bursts; publish once per burst
local SETTLE = 0.6    -- accessibility reports a new space's windows a beat late

local publishTimer, settleTimer, spacesWatcher, screenWatcher, windowFilter
local lastPayload

-- Only what the strip can draw: standard windows of visible apps on the
-- current space. Sorted by id so items append in a stable order.
--
-- The window filter maintains this set incrementally. Do not replace it with
-- visibleWindows(), whose synchronous cross-app sweep blocks every hotkey.
local function records()
  local focused = hs.window.focusedWindow()
  local focusedId = focused and focused:id()

  local wins = {}
  for _, win in ipairs(windowFilter:getWindows()) do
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
  local wins = records()
  -- hs.json.encode turns an empty Lua table into an object, not an array.
  local payload = #wins > 0 and hs.json.encode(wins) or "[]"
  if payload == lastPayload then return end
  if not write(payload) then return end

  lastPayload = payload
  hs.task.new(SKETCHYBAR, nil, { "--trigger", "hs_windows_changed" }):start()
end

local function schedule()
  if publishTimer then publishTimer:stop() end
  publishTimer = hs.timer.doAfter(COALESCE, stallprobe.wrap("sbwindows.publish", publish))
end

local function scheduleThroughSettle()
  schedule()
  if settleTimer then settleTimer:stop() end
  settleTimer = hs.timer.doAfter(SETTLE, stallprobe.wrap("sbwindows.publish", publish))
end

-- Re-publishes from scratch: use after anything that can desync the strip
-- without emitting window events of its own.
function M.refresh()
  lastPayload = nil
  publish()
end

function M.start()
  windowFilter = hs.window.filter.default
  windowFilter:subscribe({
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
