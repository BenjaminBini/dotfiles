-- App focus + window cycling. bind(mods, key, bundleID, heavy): press focuses the
-- app (launch if needed, new window if none); repeat presses cycle its
-- windows in recency order via a hold-session (see cycle.lua). Minimized
-- windows and windows of hidden apps are not listed. A heavy app that is not
-- running launches only once its shortcut has been held for HOLD_DURATION,
-- which the progress bar shows.

local cycle = require("cycle")
local launchbar = require("launchbar")
local hyperhint = require("hyperhint")
local iconflash = require("iconflash")
local recency = require("recency")
local windowops = require("windowops")

local M = {}

local function listWindows(app)
  local wins = {}
  local pid = app:pid()
  for _, w in ipairs(recency.visibleWindows()) do
    local owner = w:application()
    if owner and owner:pid() == pid then wins[#wins + 1] = w end
  end
  return recency.sort(wins)
end

-- A press that focuses a window flashes the icon through the cycle session;
-- these paths have no window to focus, so they flash from the bundle id on the
-- mouse's screen.
local function flashLaunch(bundleID)
  iconflash.flash(bundleID, hs.mouse.getCurrentScreen())
end

local HOLD_DURATION = 1

local function heavyLaunch(bundleID)
  launchbar.run({
    icon = hs.image.imageFromAppBundle(bundleID),
    label = "HOLD TO LAUNCH " .. (hs.application.nameForBundleID(bundleID) or bundleID):upper(),
    duration = HOLD_DURATION,
    screen = hs.mouse.getCurrentScreen(),
    onComplete = function()
      windowops.launchOrFocus(bundleID, "app-shortcut-launch")
      flashLaunch(bundleID)
    end,
  })
end

local function press(mods, bundleID, heavy)
  hyperhint.cancel()
  local key = "app:" .. bundleID
  if cycle.isActive(key) then
    cycle.press({ key = key, mods = mods })
    return
  end

  local app = hs.application.get(bundleID)
  if not app then
    if heavy then
      heavyLaunch(bundleID)
    else
      windowops.launchOrFocus(bundleID, "app-shortcut-launch")
      flashLaunch(bundleID)
    end
    return
  end

  local appName = app:name() or bundleID
  local win = cycle.press({
    key = key,
    mods = mods,
    revealOnHold = false, -- app lists reveal only on a second press
    flash = true, -- the icon names the app the letter stands for
    reason = "app-shortcut",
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

function M.bind(mods, key, bundleID, heavy)
  -- Releasing the shortcut before the bar fills abandons the launch.
  hs.hotkey.bind(mods, key,
    function() press(mods, bundleID, heavy) end,
    function() launchbar.cancel() end)
end

return M
