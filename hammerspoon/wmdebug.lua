-- Rows for the window-manager debug panel: one group per monitor, its slots
-- in layout order, then the windows the layout leaves alone. Text only —
-- wm owns the state, debugpanel draws what this returns.

local floating = require("floating")
local layouts = require("layouts")
local windowops = require("windowops")
local wm = require("wm")

local M = {}

local ROW = "%-20s %-8s %-24s %-22s %s"
local APP_W, STATE_W, TITLE_W = 20, 24, 26

local function row(kind, text, flags)
  flags = flags or {}
  flags.kind, flags.text = kind, text
  return flags
end

local function frameText(f)
  if not f then return "" end
  return string.format("%dx%d@%d,%d", f.w, f.h, f.x, f.y)
end

local function offSlot(cur, want)
  if not want then return false end
  return math.abs(cur.x - want.x) > 1 or math.abs(cur.y - want.y) > 1
      or math.abs(cur.w - want.w) > 1 or math.abs(cur.h - want.h) > 1
end

local function appName(win)
  local app = win:application()
  return app and app:name() or "?"
end

local function tokens(parts)
  return table.concat(parts, " ")
end

local function countLabel(count)
  return string.format("%d %s", count, count == 1 and "window" or "windows")
end

local function groupRow(label, count)
  return row("group", string.format("  %s  |  %s", label, countLabel(count)))
end

local function windowRow(win, index, wantFrame, ctx)
  local state = {}
  local focused = win:id() == ctx.focusedId
  local frameMismatch = offSlot(win:frame(), wantFrame)
  if focused then state[#state + 1] = "FOCUS" end
  if index == 1 and ctx.layout then state[#state + 1] = "MAIN" end
  if ctx.manual[win:id()] == false then state[#state + 1] = "tile:manual" end
  if frameMismatch then state[#state + 1] = "FRAME!" end

  return row("window", string.format(ROW,
    windowops.truncate(appName(win), APP_W),
    win:id(),
    windowops.truncate(tokens(state), STATE_W),
    frameText(win:frame()),
    windowops.truncate(win:title() or "", TITLE_W)), {
      focused = focused,
      warning = frameMismatch,
    })
end

-- Rows outside a slot. A window that has no floating reason either lands here
-- because the focus list is built from the window filter's cache while the
-- managed order comes from a live accessibility sweep — it is reachable but
-- untiled.
local function floatRow(win, ctx)
  local reason = floating.reason(win, ctx.manual)
  local state = { reason and ("float:" .. reason) or "unmanaged" }
  local focused = win:id() == ctx.focusedId
  if focused then table.insert(state, 1, "FOCUS") end

  return row("float", string.format(ROW,
    windowops.truncate(appName(win), APP_W),
    win:id(),
    windowops.truncate(tokens(state), STATE_W),
    frameText(win:frame()),
    windowops.truncate(win:title() or "", TITLE_W)), { focused = focused })
end

local function monitorRows(entry, index, ctx)
  local screen, slots = entry.screen, entry.slots
  local wantFrames = {}
  if entry.layout and #slots > 0 then
    if layouts.isSplit(entry.layout) then
      local split = math.max(0, math.min(entry.split or 0, #slots))
      wantFrames = layouts.splitFrames(
        entry.layout, layouts.usableFrame(screen), split, #slots - split)
    else
      wantFrames = layouts.frames(entry.layout, layouts.usableFrame(screen), #slots)
    end
  end

  local seen = {}
  for _, win in ipairs(slots) do seen[win:id()] = true end
  local floaters = {}
  for _, win in ipairs(entry.focusable) do
    if not seen[win:id()] then floaters[#floaters + 1] = win end
  end

  local header = string.format("MONITOR %d  %s · %s    %s  |  %d tiled  %d floating",
    index, windowops.screenLabel(screen), screen:name(),
    (entry.layout or "none"):upper(), #slots, #floaters)
  local rows = { row("monitor", header) }
  local screenCtx = {
    layout = entry.layout,
    manual = ctx.manual,
    focusedId = ctx.focusedId,
  }
  if layouts.isSplit(entry.layout) then
    local split = math.max(0, math.min(entry.split or 0, #slots))
    rows[#rows + 1] = groupRow("SLOT 1", split)
    for index = 1, split do
      rows[#rows + 1] = windowRow(slots[index], index, wantFrames[index], screenCtx)
    end
    rows[#rows + 1] = groupRow("SLOT 2", #slots - split)
    for index = split + 1, #slots do
      rows[#rows + 1] = windowRow(slots[index], index, wantFrames[index], screenCtx)
    end
  else
    rows[#rows + 1] = groupRow("WINDOWS", #slots)
    for index, win in ipairs(slots) do
      rows[#rows + 1] = windowRow(win, index, wantFrames[index], screenCtx)
    end
  end
  if #floaters > 0 then
    rows[#rows + 1] = row("group", string.format("  FLOATING  |  no slot  |  %s",
      countLabel(#floaters)))
    for _, win in ipairs(floaters) do
      rows[#rows + 1] = floatRow(win, screenCtx)
    end
  end
  if #slots + #floaters == 0 then
    rows[#rows + 1] = row("float", string.format(ROW, "(no windows)", "", "", "", ""))
  end
  return rows
end

-- One flat list of rows, each tagged with a kind the renderer colors.
function M.rows()
  local state = wm.internals()
  local focused = hs.window.focusedWindow()
  local ctx = {
    manual = state.manual,
    focusedId = focused and focused:id(),
  }

  local rows = {
    row("title", string.format("WM DEBUG  ·  FOCUS %s  ·  ENFORCEMENT %s",
      focused and (appName(focused) .. " #" .. focused:id()) or "none",
      state.suppressed and "PAUSED" or "READY"), { warning = state.suppressed }),
    row("columns", string.format(ROW, "APP", "ID", "STATE", "FRAME", "TITLE")),
  }
  for index, entry in ipairs(state.screens) do
    rows[#rows + 1] = row("gap", "")
    for _, r in ipairs(monitorRows(entry, index, ctx)) do rows[#rows + 1] = r end
  end
  return rows
end

return M
