-- Logged wrappers for every window mutation initiated by this config.

local iconflash = require("iconflash")

local M = {}
local console = hs.console
local styledtext = hs.styledtext
local lastLogSecond
local pending, flushTimer = {}, nil

local FLUSH_DELAY = 0.05

local GOLDEN_RATIO_CONJUGATE = 0.618033988749895
local LOG_FONT = { name = "Menlo", size = 12 }
local MAX_LOG_LINE_LENGTH = 180
local MAX_TITLE_LENGTH = 24

local ACTION_COLOR = {
  ["become-main"] = { saturation = 0.86, brightness = 0.37 },
  ["hide-app"] = { saturation = 1.00, brightness = 0.28 },
  ["launch-or-focus-app"] = { saturation = 0.90, brightness = 0.39 },
  ["move-to-screen"] = { saturation = 0.94, brightness = 0.40 },
  ["set-frame"] = { saturation = 1.00, brightness = 0.44 },
  focus = { saturation = 0.92, brightness = 0.42 },
  raise = { saturation = 0.78, brightness = 0.34 },
}

local DEFAULT_ACTION_COLOR = { saturation = 0.84, brightness = 0.36 }

local ACTION_LABEL = {
  ["become-main"] = "main",
  ["hide-app"] = "hide",
  ["launch-or-focus-app"] = "launch",
  ["move-to-screen"] = "move",
  ["set-frame"] = "frame",
}

local COLUMN_WIDTH = {
  action = 13,
  reason = 34,
  screen = 12,
  app = 24,
  id = 12,
}

local function value(getter, fallback)
  local ok, result = pcall(getter)
  if ok and result ~= nil then return result end
  return fallback
end

local function truncate(text, limit)
  if #text <= limit then return text end

  local cut = limit - 3
  while cut > 0 do
    local nextByte = text:byte(cut + 1)
    if not nextByte or nextByte < 0x80 or nextByte >= 0xC0 then break end
    cut = cut - 1
  end
  return text:sub(1, cut) .. "..."
end

local function screenID(screen)
  return value(function() return screen:getUUID() end, "")
end

local function screenLabel(screen)
  if not screen then return "" end

  local primary = hs.screen.primaryScreen()
  local targetID = screenID(screen)
  if primary and targetID == screenID(primary) then return "main" end

  local external = {}
  for _, candidate in ipairs(hs.screen.allScreens()) do
    if not primary or screenID(candidate) ~= screenID(primary) then
      external[#external + 1] = candidate
    end
  end
  table.sort(external, function(a, b)
    local af, bf = a:frame(), b:frame()
    return af.x == bf.x and af.y < bf.y or af.x < bf.x
  end)
  for index, candidate in ipairs(external) do
    if screenID(candidate) == targetID then return "ext" .. index end
  end
  return "ext?"
end

local function windowDetails(win)
  local id = value(function() return win:id() end, "?")
  local title = value(function() return win:title() end, "")
  local app = value(function() return win:application() end)
  local appName = app and value(function() return app:name() end, "") or ""
  local screen = value(function() return win:screen() end)
  return id, appName, screenLabel(screen), truncate(title, MAX_TITLE_LENGTH)
end

local function column(name, value)
  return string.format(
    "%-" .. COLUMN_WIDTH[name] .. "s",
    truncate(name .. "=" .. value, COLUMN_WIDTH[name]))
end

local function operationDetails(action, reason, screenName, appName, id, title)
  return table.concat({
    column("action", ACTION_LABEL[action] or action),
    column("reason", reason),
    column("screen", screenName),
    column("app", appName),
    column("id", tostring(id)),
    "title=" .. title,
  }, " ")
end

local function frameDetails(frame)
  return string.format("{x=%.0f,y=%.0f,w=%.0f,h=%.0f}", frame.x, frame.y, frame.w, frame.h)
end

local function beginLogEntry(second)
  if lastLogSecond and second ~= lastLogSecond then
    console.printStyledtext("")
  end
  lastLogSecond = second
end

local function operationColor(second, action)
  local variation = ACTION_COLOR[action] or DEFAULT_ACTION_COLOR
  return {
    -- The golden-ratio step keeps consecutive seconds well separated in hue.
    hue = (second * GOLDEN_RATIO_CONJUGATE) % 1,
    saturation = variation.saturation,
    brightness = variation.brightness,
    alpha = 1,
  }
end

local function printOperation(action, message, params, second)
  beginLogEntry(second)
  local timestamp = os.date("%Y-%m-%d %H:%M:%S", second)
  local timestampedMessage = timestamp .. ": " .. message
  if params and params ~= "" then
    timestampedMessage = timestampedMessage
      .. "\n" .. string.rep(" ", #timestamp + 2) .. "params: " .. params
  end
  timestampedMessage = timestampedMessage:gsub("[^\n]+", function(line)
    return truncate(line, MAX_LOG_LINE_LENGTH)
  end)
  console.printStyledtext(styledtext.new(timestampedMessage, {
    color = operationColor(second, action),
    font = LOG_FONT,
  }))
end

-- Lines are built and printed off the critical path of the operation they
-- describe: the accessibility reads behind the columns cost ~1ms, and up to
-- 13ms against an app that is busy activating, plus ~1ms for the console
-- write. Queued work waits out the icon flash — dropped frames there are
-- visible, a log line arriving 50ms late is not. The columns therefore
-- describe the window as of the flush; what an operation changed goes in
-- params, which is built eagerly by the caller.
local function flush()
  if iconflash.isAnimating() then
    flushTimer = hs.timer.doAfter(FLUSH_DELAY, flush)
    return
  end
  flushTimer = nil
  local queued = pending
  pending = {}
  for _, entry in ipairs(queued) do entry() end
end

local function defer(entry)
  pending[#pending + 1] = entry
  if not flushTimer then flushTimer = hs.timer.doAfter(FLUSH_DELAY, flush) end
end

-- Shared with the panels so they name screens and clip text the way the log does.
M.screenLabel = screenLabel
M.truncate = truncate

function M.log(action, win, reason, params)
  local second = os.time()
  defer(function()
    local id, appName, screenName, title = windowDetails(win)
    printOperation(action, string.format(
      "[win] %s",
      operationDetails(action, reason, screenName, appName, id, title)), params, second)
  end)
end

function M.launchOrFocus(bundleID, reason)
  local second = os.time()
  defer(function()
    printOperation("launch-or-focus-app", string.format(
      "[win] %s",
      operationDetails("launch-or-focus-app", reason, "", bundleID, "-", "")), nil, second)
  end)
  return hs.application.launchOrFocusByBundleID(bundleID)
end

function M.focus(win, reason)
  M.log("focus", win, reason, "method=hammerspoon")
  return win:focus()
end

function M.raise(win, reason)
  M.log("raise", win, reason)
  return win:raise()
end

function M.becomeMain(win, reason)
  M.log("become-main", win, reason)
  return win:becomeMain()
end

function M.setFrame(win, frame, duration, reason, before)
  before = before or value(function() return win:frame() end, frame)
  M.log("set-frame", win, reason, string.format(
    "from=%s to=%s duration=%.2f",
    frameDetails(before), frameDetails(frame), duration or 0))
  return win:setFrame(frame, duration)
end

function M.moveToScreen(win, screen, reason)
  M.log("move-to-screen", win, reason, "target=" .. screenLabel(screen))
  return win:moveToScreen(screen)
end

function M.hideApp(app, win, reason)
  M.log("hide-app", win, reason, string.format(
    "pid=%s", tostring(value(function() return app:pid() end, "?"))))
  return app:hide()
end

return M
