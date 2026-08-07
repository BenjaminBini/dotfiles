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

-- Two columns, stacked evenly within each; the first column (with the main
-- window) takes the extra one when the count is odd.
layout["2-cols"] = function(sf, n, gap)
  if n == 1 then return { sf } end
  local frames = {}
  local firstCount = math.ceil(n / 2)
  local colW = (sf.w - gap) / 2
  for i = 1, n do
    local inFirst = i <= firstCount
    local rows = inFirst and firstCount or (n - firstCount)
    local row = inFirst and (i - 1) or (i - firstCount - 1)
    local cellH = (sf.h - (rows - 1) * gap) / rows
    frames[i] = {
      x = inFirst and sf.x or (sf.x + colW + gap),
      y = sf.y + row * (cellH + gap),
      w = colW,
      h = cellH,
    }
  end
  return frames
end

-- 2-cols turned 90°: two rows, side by side within each.
layout["2-rows"] = function(sf, n, gap)
  if n == 1 then return { sf } end
  local frames = {}
  local firstCount = math.ceil(n / 2)
  local rowH = (sf.h - gap) / 2
  for i = 1, n do
    local inFirst = i <= firstCount
    local cols = inFirst and firstCount or (n - firstCount)
    local col = inFirst and (i - 1) or (i - firstCount - 1)
    local cellW = (sf.w - (cols - 1) * gap) / cols
    frames[i] = {
      x = sf.x + col * (cellW + gap),
      y = inFirst and sf.y or (sf.y + rowH + gap),
      w = cellW,
      h = rowH,
    }
  end
  return frames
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
