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

local START, FINISH = 90, 180 -- icon square, points
local DURATION = 0.35
local FPS = 60 -- fallback only: the native path runs no frame loop

package.cpath = hs.configdir .. "/native/?.so;" .. package.cpath
local loaded, native = pcall(require, "iconflash_native")
if not loaded then
  hs.printf("iconflash: native module unavailable, using canvas fallback: %s", native)
  native = nil
end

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

-- Flash for a window that just took focus: its app's icon, on its own screen.
function M.flashWindow(win)
  local app = win and win:application()
  local bundleID = app and app:bundleID()
  if not bundleID then return end
  M.flash(bundleID, win:screen())
end

return M
