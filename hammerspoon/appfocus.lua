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

-- A press that focuses a window flashes the icon through the cycle session;
-- these paths have no window to focus, so they flash from the bundle id on the
-- mouse's screen.
local function flashLaunch(bundleID)
  iconflash.flash(bundleID, hs.mouse.getCurrentScreen())
end

local function press(mods, bundleID)
  local key = "app:" .. bundleID
  if cycle.isActive(key) then
    cycle.press({ key = key, mods = mods })
    return
  end

  local app = hs.application.get(bundleID)
  if not app then
    windowops.launchOrFocus(bundleID, "app-shortcut-launch")
    flashLaunch(bundleID)
    return
  end

  local appName = app:name() or bundleID
  local win = cycle.press({
    key = key,
    mods = mods,
    revealOnHold = false, -- app lists reveal only on a second press
    flash = true, -- the icon names the app the letter stands for
    title = appName,
    list = function() return listWindows(app) end,
    label = function(w)
      local t = w:title()
      return t ~= "" and t or appName
    end,
  })
  if not win then
    -- ponytail: reopen via launchOrFocus makes most apps create a window;
    -- add per-app "New Window" menu handling if some app doesn't.
    windowops.launchOrFocus(bundleID, "app-shortcut-create-window")
    flashLaunch(bundleID)
  end
end

function M.bind(mods, key, bundleID)
  hs.hotkey.bind(mods, key, function() press(mods, bundleID) end)
end

return M
