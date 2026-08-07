-- CRT-styled toast: a short self-hiding message near the bottom of a screen.

local crt = require("crt")

local M = {}

local canvas, timer

local TEXT_SIZE = 14
local CHAR_W = TEXT_SIZE * 0.62 -- Menlo advance width
local PAD_X, PAD_Y = 18, 10
local BOTTOM_MARGIN = 80
local DURATION = 1.6

function M.hide()
  if canvas then canvas:delete(); canvas = nil end
  if timer then timer:stop(); timer = nil end
end

function M.show(msg, screen)
  M.hide()
  msg = string.upper(msg)
  screen = screen or hs.screen.mainScreen()

  local sf = screen:frame()
  local w = math.ceil(#msg * CHAR_W) + 2 * PAD_X
  local h = TEXT_SIZE + 2 * PAD_Y + 4
  canvas = hs.canvas.new({
    x = sf.x + (sf.w - w) / 2,
    y = sf.y + sf.h - BOTTOM_MARGIN - h,
    w = w,
    h = h,
  })

  crt.beginPanel(canvas)
  canvas[#canvas + 1] = {
    type = "text",
    text = msg,
    textSize = TEXT_SIZE,
    textFont = crt.font,
    textColor = crt.colors.bright,
    textAlignment = "center",
    withShadow = true,
    shadow = crt.glow,
    frame = { x = 0, y = PAD_Y, w = w, h = TEXT_SIZE + 6 },
  }
  crt.scanlines(canvas, w, h)
  canvas:level(hs.canvas.windowLevels.overlay)
  canvas:show()
  timer = hs.timer.doAfter(DURATION, M.hide)
end

return M
