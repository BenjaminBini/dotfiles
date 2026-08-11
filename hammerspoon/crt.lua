-- Green-phosphor CRT theme shared by every Hammerspoon panel (overlay,
-- cheatsheet, toast): colors, font, clipped panel background, scanlines.

local M = {}

M.font = "Menlo"

M.colors = {
  bg = { red = 0, green = 0.01, blue = 0, alpha = 1 },
  bright = { red = 0.3, green = 1.0, blue = 0.3, alpha = 1 },
  text = { red = 0.25, green = 0.95, blue = 0.25, alpha = 1 },
  dim = { red = 0.18, green = 0.68, blue = 0.18, alpha = 1 },
  barText = { red = 0, green = 0.12, blue = 0, alpha = 1 },
  scanline = { red = 0, green = 0, blue = 0, alpha = 0.12 },
}

-- Phosphor bloom: set `withShadow = true, shadow = crt.glow` on an element.
-- Tight blur with high alpha — panel text is small, so the halo must be
-- dense to read as glow rather than vanish.
M.glow = {
  blurRadius = 6,
  color = { red = 0.2, green = 1.0, blue = 0.3, alpha = 0.85 },
  offset = { h = 0, w = 0 },
}

local SCAN_SPACING = 3

-- Docked panels sit in the bottom-right corner, inset far enough to clear
-- SketchyBar (layouts.gaps.bottom) with the same gutter the layouts use.
M.margin = { right = 20, bottom = 80 }

function M.panelFrame(screen, w, h)
  local sf = (screen or hs.screen.mainScreen()):frame()
  return {
    x = sf.x + sf.w - w - M.margin.right,
    y = sf.y + sf.h - h - M.margin.bottom,
    w = w,
    h = h,
  }
end

-- Dead center of the screen.
function M.centerFrame(screen, w, h)
  local sf = (screen or hs.screen.mainScreen()):frame()
  return {
    x = sf.x + (sf.w - w) / 2,
    y = sf.y + (sf.h - h) / 2,
    w = w,
    h = h,
  }
end

-- Centered along the bottom edge, on the same line as the docked panels.
function M.bottomCenterFrame(screen, w, h)
  local sf = (screen or hs.screen.mainScreen()):frame()
  return {
    x = sf.x + (sf.w - w) / 2,
    y = sf.y + sf.h - h - M.margin.bottom,
    w = w,
    h = h,
  }
end

-- Tallest a docked panel can be on `screen` before it runs off the top.
function M.panelMaxHeight(screen)
  local sf = (screen or hs.screen.mainScreen()):frame()
  return sf.h - M.margin.bottom - 40
end

-- Square panel background. action="fill" everywhere: canvas rectangles
-- default to strokeAndFill, and the implicit opaque stroke is thicker than
-- a hairline.
function M.panelElement()
  return {
    type = "rectangle",
    action = "fill",
    fillColor = M.colors.bg,
  }
end

function M.beginPanel(canvas)
  canvas[#canvas + 1] = M.panelElement()
end

-- The over-text raster: hairline lines, faint enough to keep text readable.
function M.scanlineElements(w, h)
  local els = {}
  for y = 0, h, SCAN_SPACING do
    els[#els + 1] = {
      type = "rectangle",
      action = "fill",
      frame = { x = 0, y = y, w = w, h = 0.5 },
      fillColor = M.colors.scanline,
    }
  end
  return els
end

function M.scanlines(canvas, w, h)
  for _, el in ipairs(M.scanlineElements(w, h)) do
    canvas[#canvas + 1] = el
  end
end

return M
