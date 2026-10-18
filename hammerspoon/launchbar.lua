-- Hold-to-launch progress bar. A heavy app's shortcut arms this instead of
-- launching: the bar fills for the hold duration, and only a bar that reaches
-- the end runs the launch (see appfocus.lua).

local crt = require("crt")

local M = {}

local W, H, PAD = 300, 54, 12
local ICON = 30
local BAR_H = 12
local FRAME_INTERVAL = 1 / 60

local FILL = 4 -- element index of the growing bar (bg, icon, track, fill)

local canvas, timer, onComplete, startedAt, duration

local function barTrack()
  local x = PAD + ICON + 10
  return { x = x, y = H - PAD - BAR_H, w = W - x - PAD, h = BAR_H }
end

local function teardown()
  if timer then timer:stop(); timer = nil end
  if canvas then canvas:delete(); canvas = nil end
  onComplete = nil
end

-- Called when the shortcut is released before the bar fills.
function M.cancel()
  teardown()
end

function M.isRunning()
  return canvas ~= nil
end

-- opts: icon, label, duration (seconds), screen, onComplete.
function M.run(opts)
  teardown()

  local screen = opts.screen or hs.screen.mainScreen()
  canvas = hs.canvas.new(crt.bottomCenterFrame(screen, W, H))
  local track = barTrack()

  local els = {
    crt.panelElement(),
    opts.icon
        and { type = "image", image = opts.icon, imageScaling = "scaleToFit",
              frame = { x = PAD, y = (H - ICON) / 2, w = ICON, h = ICON } }
        or { type = "rectangle", action = "fill", fillColor = { alpha = 0 },
             frame = { x = PAD, y = (H - ICON) / 2, w = ICON, h = ICON } },
    { type = "rectangle", action = "strokeAndFill", fillColor = crt.colors.barText,
      strokeColor = crt.colors.dim, strokeWidth = 1, frame = track },
    { type = "rectangle", action = "fill", fillColor = crt.colors.bright,
      withShadow = true, shadow = crt.glow,
      frame = { x = track.x, y = track.y, w = 0, h = track.h } },
    { type = "text", text = opts.label, textSize = 13, textFont = crt.font,
      textColor = crt.colors.text, withShadow = true, shadow = crt.glow,
      frame = { x = track.x, y = PAD - 2, w = track.w, h = 20 } },
  }
  for _, el in ipairs(crt.scanlineElements(W, H)) do els[#els + 1] = el end

  canvas:appendElements(table.unpack(els))
  canvas:level(hs.canvas.windowLevels.overlay)
  canvas:behavior({ "canJoinAllSpaces", "stationary" })
  canvas:show()

  onComplete, duration, startedAt = opts.onComplete, opts.duration, hs.timer.secondsSinceEpoch()
  timer = hs.timer.doEvery(FRAME_INTERVAL, function()
    local progress = (hs.timer.secondsSinceEpoch() - startedAt) / duration
    if progress >= 1 then
      local done = onComplete
      teardown()
      if done then done() end
      return
    end
    canvas:elementAttribute(FILL, "frame",
      { x = track.x, y = track.y, w = track.w * progress, h = track.h })
  end)
end

return M
