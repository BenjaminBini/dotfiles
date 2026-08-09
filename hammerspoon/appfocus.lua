-- App focus + window cycling. bind(mods, key, bundleID): press focuses the
-- app (launch if needed, new window if none); repeat presses cycle its
-- windows in recency order via a hold-session (see cycle.lua). Minimized
-- windows and windows of hidden apps are not listed.

local cycle = require("cycle")
local iconflash = require("iconflash")
local recency = require("recency")
local windowops = require("windowops")

local M = {}

local function listWindows(app)
  local wins = {}
  if app:isHidden() then return wins end
  for _, w in ipairs(app:allWindows()) do
    if w:isStandard() and not w:isMinimized() then wins[#wins + 1] = w end
  end
  return recency.sort(wins)
end

-- Flash the app icon on the target window's screen — skipped once the list
-- is revealed, which gives its own feedback.
local function flash(bundleID, win, revealed)
  if revealed then return end
  local screen = win and win:screen() or hs.mouse.getCurrentScreen()
  iconflash.flash(bundleID, screen)
end

local function press(mods, bundleID)
  local key = "app:" .. bundleID
  if cycle.isActive(key) then
    cycle.press({ key = key, mods = mods }) -- onFocus from session start flashes
    return
  end

  local app = hs.application.get(bundleID)
  if not app then
    windowops.launchOrFocus(bundleID, "app-shortcut-launch")
    flash(bundleID, nil, false)
    return
  end

  local appName = app:name() or bundleID
  local win = cycle.press({
    key = key,
    mods = mods,
    revealOnHold = false, -- app lists reveal only on a second press
    title = appName,
    list = function() return listWindows(app) end,
    label = function(w)
      local t = w:title()
      return t ~= "" and t or appName
    end,
    onFocus = function(w, revealed) flash(bundleID, w, revealed) end,
  })
  if not win then
    -- ponytail: reopen via launchOrFocus makes most apps create a window;
    -- add per-app "New Window" menu handling if some app doesn't.
    windowops.launchOrFocus(bundleID, "app-shortcut-create-window")
    flash(bundleID, nil, false)
  end
end

function M.bind(mods, key, bundleID)
  hs.hotkey.bind(mods, key, function() press(mods, bundleID) end)
end

return M
