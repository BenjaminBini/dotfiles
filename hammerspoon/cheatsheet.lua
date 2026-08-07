-- Toggleable keybinding cheatsheet, drawn on every screen.
-- sections: { { title = "Focus", items = { { "hyper J/K", "cycle windows" }, ... } }, ... }

local crt = require("crt")

local M = {}

local canvases = {}
local closeTimer

local ROW_H, PAD, W = 24, 16, 600
local KEY_W = 190
local IDLE_CLOSE_SECS = 5 -- auto-close after this long without the mouse over it

local function hide()
  for _, c in ipairs(canvases) do c:delete() end
  canvases = {}
  if closeTimer then closeTimer:stop(); closeTimer = nil end
end

local function mouseIsOver()
  local p = hs.mouse.absolutePosition()
  for _, c in ipairs(canvases) do
    local f = c:frame()
    if p.x >= f.x and p.x <= f.x + f.w and p.y >= f.y and p.y <= f.y + f.h then
      return true
    end
  end
  return false
end

local function startCloseTimer()
  local idle = 0
  closeTimer = hs.timer.doEvery(1, function()
    idle = mouseIsOver() and 0 or idle + 1
    if idle >= IDLE_CLOSE_SECS then hide() end
  end)
end

local function rowCount(sections)
  local n = 0
  for _, s in ipairs(sections) do n = n + 1 + #s.items end
  return n
end

local function buildCanvas(screen, sections)
  local sf = screen:frame()
  local h = PAD * 2 + rowCount(sections) * ROW_H
  local canvas = hs.canvas.new({
    x = sf.x + (sf.w - W) / 2,
    y = sf.y + (sf.h - h) / 2,
    w = W,
    h = h,
  })

  crt.beginPanel(canvas)

  local y = PAD
  for _, section in ipairs(sections) do
    canvas[#canvas + 1] = {
      type = "text",
      text = string.upper(section.title),
      textSize = 13,
      textFont = crt.font,
      textColor = crt.colors.bright,
      withShadow = true,
      shadow = crt.glow,
      frame = { x = PAD, y = y + 4, w = W - 2 * PAD, h = ROW_H - 4 },
    }
    y = y + ROW_H
    for _, item in ipairs(section.items) do
      canvas[#canvas + 1] = {
        type = "text",
        text = item[1],
        textSize = 13,
        textFont = crt.font,
        textColor = crt.colors.text,
        withShadow = true,
        shadow = crt.glow,
        frame = { x = PAD + 8, y = y + 3, w = KEY_W, h = ROW_H - 4 },
      }
      canvas[#canvas + 1] = {
        type = "text",
        text = item[2],
        textSize = 13,
        textFont = crt.font,
        textColor = crt.colors.dim,
        withShadow = true,
        shadow = crt.glow,
        frame = { x = PAD + 8 + KEY_W, y = y + 3, w = W - 2 * PAD - KEY_W - 8, h = ROW_H - 4 },
      }
      y = y + ROW_H
    end
  end

  crt.scanlines(canvas, W, h)
  canvas:level(hs.canvas.windowLevels.overlay)
  canvas:show()
  return canvas
end

function M.toggle(sections)
  if #canvases > 0 then
    hide()
    return
  end
  for _, screen in ipairs(hs.screen.allScreens()) do
    canvases[#canvases + 1] = buildCanvas(screen, sections)
  end
  startCloseTimer()
end

return M
