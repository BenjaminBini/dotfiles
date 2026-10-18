-- Pure layout math: each layout maps (usable frame, window count) to one
-- frame per slot. Slot 1 is the main window: first column, first row,
-- top-left cell, or front of the cascade.

local M = {}

-- Matches the [gaps] block in aerospace.toml; the bottom inset clears SketchyBar.
M.gaps = { top = 20, bottom = 60, left = 20, right = 20, inner = 20 }

M.names = { "2-cols", "2-rows", "grid", "stacked", "maxed" }

-- screen:frame() already excludes the menu bar and Dock.
function M.usableFrame(screen)
  local f = screen:frame()
  local g = M.gaps
  return { x = f.x + g.left, y = f.y + g.top, w = f.w - g.left - g.right, h = f.h - g.top - g.bottom }
end

local layout = {}

function M.isSplit(name)
  return name == "2-cols" or name == "2-rows"
end

-- The two durable regions for split layouts. These exist even when empty, so
-- callers can draw and target a drop zone without inventing a phantom window.
function M.regions(name, sf)
  local gap = M.gaps.inner
  if name == "2-cols" then
    local w = (sf.w - gap) / 2
    return {
      { x = sf.x, y = sf.y, w = w, h = sf.h },
      { x = sf.x + w + gap, y = sf.y, w = w, h = sf.h },
    }
  end
  if name == "2-rows" then
    local h = (sf.h - gap) / 2
    return {
      { x = sf.x, y = sf.y, w = sf.w, h = h },
      { x = sf.x, y = sf.y + h + gap, w = sf.w, h = h },
    }
  end
end

local function divided(region, count, axis, gap)
  local frames = {}
  if count == 0 then return frames end
  local extent = axis == "y" and region.h or region.w
  local cell = (extent - (count - 1) * gap) / count
  for i = 1, count do
    frames[i] = {
      x = region.x + (axis == "x" and (i - 1) * (cell + gap) or 0),
      y = region.y + (axis == "y" and (i - 1) * (cell + gap) or 0),
      w = axis == "x" and cell or region.w,
      h = axis == "y" and cell or region.h,
    }
  end
  return frames
end

-- Stable split-layout math. Windows are ordered region 1 then region 2;
-- changing one count never changes any window's region.
function M.splitFrames(name, sf, firstCount, secondCount)
  local regions = assert(M.regions(name, sf), "not a split layout: " .. tostring(name))
  local axis = name == "2-cols" and "y" or "x"
  local frames = {}
  for _, frame in ipairs(divided(regions[1], firstCount, axis, M.gaps.inner)) do
    frames[#frames + 1] = frame
  end
  for _, frame in ipairs(divided(regions[2], secondCount, axis, M.gaps.inner)) do
    frames[#frames + 1] = frame
  end
  return frames
end

-- Layout activation balances once. The window manager calls splitFrames()
-- directly afterward with its persisted boundary.
layout["2-cols"] = function(sf, n)
  local firstCount = math.ceil(n / 2)
  return M.splitFrames("2-cols", sf, firstCount, n - firstCount)
end

layout["2-rows"] = function(sf, n)
  local firstCount = math.ceil(n / 2)
  return M.splitFrames("2-rows", sf, firstCount, n - firstCount)
end

-- Even grid, row-major from top-left: cols = ceil(sqrt(n)).
layout["grid"] = function(sf, n, gap)
  if n == 1 then return { sf } end
  local frames = {}
  local cols = math.ceil(math.sqrt(n))
  local rows = math.ceil(n / cols)
  local cellW = (sf.w - (cols - 1) * gap) / cols
  local cellH = (sf.h - (rows - 1) * gap) / rows
  for i = 1, n do
    local idx = i - 1
    frames[i] = {
      x = sf.x + (idx % cols) * (cellW + gap),
      y = sf.y + math.floor(idx / cols) * (cellH + gap),
      w = cellW,
      h = cellH,
    }
  end
  return frames
end

-- Cascade with a diagonal offset. Slot 1 sits at the largest offset and is
-- raised to the front (see wm.apply), so the windows behind it peek out
-- up-left with their title bars visible.
layout["stacked"] = function(sf, n, _gap)
  local frames = {}
  local baseW, baseH = sf.w * 0.85, sf.h * 0.85
  local maxOffset = math.min(sf.w - baseW, sf.h - baseH)
  local step = n > 1 and math.min(30, maxOffset / (n - 1)) or 0
  for i = 1, n do
    local off = (n - i) * step
    frames[i] = { x = sf.x + off, y = sf.y + off, w = baseW, h = baseH }
  end
  return frames
end

-- Every window fills the usable frame; slot 1 is raised to the front
-- (see wm.apply).
layout["maxed"] = function(sf, n, _gap)
  local frames = {}
  for i = 1, n do frames[i] = { x = sf.x, y = sf.y, w = sf.w, h = sf.h } end
  return frames
end

-- name must be one of M.names; n >= 1.
function M.frames(name, sf, n)
  return layout[name](sf, n, M.gaps.inner)
end

return M
