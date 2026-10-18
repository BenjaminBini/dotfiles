-- Zooming, fading app-icon flash: quick visual confirmation of which app a
-- focus shortcut targeted, drawn in the middle of the focused window's screen.
--
-- The animation belongs to Core Animation, which interpolates it in the render
-- server, so main-thread work in Hammerspoon cannot stutter it. Build the
-- native module with: native/build-iconflash.sh. Without it the canvas
-- fallback draws the same curves from a Lua timer, and does drop frames when
-- the main thread is busy.

local crt = require("crt")

local M = {}

local START, FINISH = 90, 540 -- icon square, points
local DURATION = 0.35
local FPS = 60 -- fallback only: the native path runs no frame loop

package.cpath = hs.configdir .. "/native/?.so;" .. package.cpath
local loaded, native = pcall(require, "iconflash_native")
if not loaded then
  hs.printf("iconflash: native module unavailable, using canvas fallback: %s", native)
  native = nil
end

-- The flash needs to know which screen the window is on, which the same module
-- that focuses windows can answer from the WindowServer.
local loadedWindowServer, windowserver = pcall(require, "windowfocus_native")
if not loadedWindowServer then windowserver = nil end

local canvas, timer
local icons = {} -- bundleID -> hs.image (false = lookup failed)

local function icon(bundleID)
  if icons[bundleID] == nil then
    icons[bundleID] = hs.image.imageFromAppBundle(bundleID) or false
  end
  return icons[bundleID] or nil
end

local function stopCanvas()
  if timer then timer:stop(); timer = nil end
  if canvas then canvas:delete(); canvas = nil end
end

-- The curves the native path samples into keyframes, stepped from a timer.
local function canvasFlash(bundleID, frame)
  local img = icon(bundleID)
  if not img then return end
  stopCanvas()

  canvas = hs.canvas.new(frame)
  local inset = (FINISH - START) / 2
  canvas[1] = {
    type = "image",
    image = img,
    imageScaling = "scaleToFit",
    frame = { x = inset, y = inset, w = START, h = START },
  }
  canvas:level(hs.canvas.windowLevels.overlay)
  canvas:show()

  local t0 = hs.timer.secondsSinceEpoch()
  timer = hs.timer.doEvery(1 / FPS, function()
    local t = (hs.timer.secondsSinceEpoch() - t0) / DURATION
    if t >= 1 then
      stopCanvas()
      return
    end
    local eased = 1 - (1 - t) ^ 2 -- ease-out zoom
    local size = START + (FINISH - START) * eased
    local off = (FINISH - size) / 2
    canvas:elementAttribute(1, "frame", { x = off, y = off, w = size, h = size })
    canvas:alpha(1 - t * t) -- fade accelerates toward the end
  end)
end

function M.flash(bundleID, screen)
  local frame = crt.centerFrame(screen, FINISH, FINISH)
  if native then
    local ok, err = native.flash(bundleID, frame.x, frame.y, FINISH, START / FINISH, DURATION)
    if ok then return end
    hs.printf("iconflash: native flash failed, using canvas fallback: %s", err)
  end
  canvasFlash(bundleID, frame)
end

-- The screen a window sits on, taken from the WindowServer's own record of where
-- it is. hs.window:screen() asks the window's app, and this runs right after a
-- focus, when that app is still busy enough to make the answer cost as much as
-- the focus itself.
local function screenForWindow(win)
  if windowserver then
    local x, y, w, h = windowserver.bounds(win:id())
    if x then
      local centerX, centerY = x + w / 2, y + h / 2
      for _, candidate in ipairs(hs.screen.allScreens()) do
        local frame = candidate:fullFrame()
        if centerX >= frame.x and centerX < frame.x + frame.w
            and centerY >= frame.y and centerY < frame.y + frame.h then
          return candidate
        end
      end
    end
  end
  return win:screen()
end

-- Flash for a window that just took focus: its app's icon, on its own screen.
function M.flashWindow(win)
  local app = win and win:application()
  local bundleID = app and app:bundleID()
  if not bundleID then return end
  M.flash(bundleID, screenForWindow(win))
end

return M
