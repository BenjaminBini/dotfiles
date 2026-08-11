-- Zooming, fading app-icon flash: quick visual confirmation of which app a
-- focus shortcut targeted, drawn in the middle of the focused window's screen.

local crt = require("crt")

local M = {}

local canvas, timer

local START, FINISH = 90, 180 -- icon square, points
local DURATION = 0.35
local FPS = 60

local icons = {} -- bundleID -> hs.image (false = lookup failed)

local function icon(bundleID)
  if icons[bundleID] == nil then
    icons[bundleID] = hs.image.imageFromAppBundle(bundleID) or false
  end
  return icons[bundleID] or nil
end

function M.hide()
  if timer then timer:stop(); timer = nil end
  if canvas then canvas:delete(); canvas = nil end
end

-- True while frames are being drawn. Main-thread work of any weight run now
-- lands as dropped frames, so callers that can wait should.
function M.isAnimating()
  return timer ~= nil
end

function M.flash(bundleID, screen)
  local img = icon(bundleID)
  if not img then return end
  M.hide()

  canvas = hs.canvas.new(crt.centerFrame(screen, FINISH, FINISH))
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
      M.hide()
      return
    end
    local eased = 1 - (1 - t) ^ 2 -- ease-out zoom
    local size = START + (FINISH - START) * eased
    local off = (FINISH - size) / 2
    canvas:elementAttribute(1, "frame", { x = off, y = off, w = size, h = size })
    canvas:alpha(1 - t * t) -- fade accelerates toward the end
  end)
end

-- Flash for a window that just took focus: its app's icon, on its own screen.
function M.flashWindow(win)
  local app = win and win:application()
  local bundleID = app and app:bundleID()
  if not bundleID then return end
  M.flash(bundleID, win:screen())
end

return M
