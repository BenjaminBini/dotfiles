-- Focus-recency tracking (see CONTEXT.md, "Recency order"): window ids,
-- most recently focused first. Cycling freezes the order for the duration
-- of a hold; commit() records the window the hold ended on as most recent.

local M = {}

local order = {} -- window ids, most recent first
local frozen = false
local wf

local function bump(id)
  local bumped = { id }
  for _, other in ipairs(order) do
    if other ~= id then bumped[#bumped + 1] = other end
  end
  order = bumped
end

local function remove(id)
  local pruned = {}
  for _, other in ipairs(order) do
    if other ~= id then pruned[#pruned + 1] = other end
  end
  order = pruned
end

function M.freeze() frozen = true end

-- Unfreeze; `win` (or the focused window) becomes the new most recent.
function M.commit(win)
  frozen = false
  win = win or hs.window.focusedWindow()
  if win then pcall(function() bump(win:id()) end) end
end

-- New list: known windows by recency, never-focused ones last (by id).
function M.sort(wins)
  local rank = {}
  for i, id in ipairs(order) do rank[id] = i end
  local sorted = { table.unpack(wins) }
  table.sort(sorted, function(a, b)
    local ra, rb = rank[a:id()], rank[b:id()]
    if ra and rb then return ra < rb end
    if ra ~= nil or rb ~= nil then return ra ~= nil end
    return a:id() < b:id()
  end)
  return sorted
end

-- Cached visible-window list from the windowfilter — much cheaper than
-- hs.window.visibleWindows()'s full accessibility sweep.
function M.visibleWindows()
  if not wf then return hs.window.visibleWindows() end
  return wf:getWindows()
end

function M.start()
  local stacked = hs.window.orderedWindows() -- front-to-back z-order
  for i = #stacked, 1, -1 do bump(stacked[i]:id()) end

  wf = hs.window.filter.default
  wf:subscribe(hs.window.filter.windowFocused, function(win)
    if win and not frozen then bump(win:id()) end
  end)
  wf:subscribe(hs.window.filter.windowDestroyed, function(win)
    if win then remove(win:id()) end
  end)
end

return M
