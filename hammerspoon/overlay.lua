-- Transient window-list overlay drawn on one screen: a title, one row per
-- item, the active row highlighted. Purely a renderer — cycle.lua owns when
-- it appears and disappears, and on which screen.

local crt = require("crt")

local M = {}

local canvases = {}
local activeIdx

local W, ROW_H, PAD, HEADER_H = 460, 30, 12, 36

-- Fixed element indexes so setActive can mutate elements in place:
-- 1 = background, 2 = title, 3 = highlight bar, then two elements per row
-- (icon, text): row i's icon is at BAR + 2i - 1, its text at BAR + 2i.
local BAR = 3
local ICON = ROW_H - 8

local function textIndex(i) return BAR + 2 * i end

local function barFrame(i)
  return { x = 6, y = HEADER_H + (i - 1) * ROW_H, w = W - 12, h = ROW_H - 4 }
end

function M.hide()
  for _, c in ipairs(canvases) do c:delete() end
  canvases = {}
  activeIdx = nil
end

local function buildCanvas(screen, title, items, active)
  local sf = screen:frame()
  local h = HEADER_H + ROW_H * #items + PAD
  local canvas = hs.canvas.new({
    x = sf.x + (sf.w - W) / 2,
    y = sf.y + sf.h * 0.3,
    w = W,
    h = h,
  })

  -- One batched appendElements call: appending element-by-element crosses
  -- the Lua/ObjC bridge per element and makes the reveal visibly slow.
  local els = { crt.panelElement() }
  els[#els + 1] = {
    type = "text",
    text = string.upper(title),
    textSize = 13,
    textFont = crt.font,
    textColor = crt.colors.dim,
    withShadow = true,
    shadow = crt.glow,
    frame = { x = PAD, y = 10, w = W - 2 * PAD, h = 20 },
  }
  els[#els + 1] = {
    type = "rectangle",
    action = "fill",
    fillColor = crt.colors.bright,
    withShadow = true,
    shadow = crt.glow,
    frame = barFrame(active),
  }

  for i, item in ipairs(items) do
    local y = HEADER_H + (i - 1) * ROW_H
    local isActive = i == active
    local iconFrame = { x = PAD, y = y + 3, w = ICON, h = ICON }
    -- Icon-less rows get an invisible placeholder to keep indexes fixed.
    els[#els + 1] = item.icon
        and { type = "image", image = item.icon, imageScaling = "scaleToFit", frame = iconFrame }
        or { type = "rectangle", action = "fill", fillColor = { alpha = 0 }, frame = iconFrame }
    els[#els + 1] = {
      type = "text",
      text = item.text,
      textSize = 14,
      textFont = crt.font,
      textColor = isActive and crt.colors.barText or crt.colors.text,
      withShadow = not isActive,
      shadow = crt.glow,
      frame = { x = PAD + ICON + 8, y = y + 5, w = W - 2 * PAD - ICON - 8, h = ROW_H - 8 },
    }
  end

  for _, el in ipairs(crt.scanlineElements(W, h)) do
    els[#els + 1] = el
  end

  canvas:appendElements(table.unpack(els))
  canvas:level(hs.canvas.windowLevels.overlay)
  canvas:show()
  return canvas
end

function M.show(title, items, active, screen)
  M.hide()
  canvases[1] = buildCanvas(screen or hs.screen.mainScreen(), title, items, active)
  activeIdx = active
end

-- Move the highlight without rebuilding the canvases — a full rebuild per
-- press is visibly slow with the scanline raster.
function M.setActive(i)
  if #canvases == 0 or i == activeIdx then return end
  for _, c in ipairs(canvases) do
    c:elementAttribute(BAR, "frame", barFrame(i))
    if activeIdx then
      c:elementAttribute(textIndex(activeIdx), "textColor", crt.colors.text)
      c:elementAttribute(textIndex(activeIdx), "withShadow", true)
    end
    c:elementAttribute(textIndex(i), "textColor", crt.colors.barText)
    c:elementAttribute(textIndex(i), "withShadow", false)
  end
  activeIdx = i
end

return M
