-- Rows for the window-manager debug panel: one group per monitor, its slots
-- in layout order, then the windows the layout leaves alone. Text only —
-- wm owns the state, debugpanel draws what this returns.

local floating = require("floating")
local layouts = require("layouts")
local windowops = require("windowops")
local wm = require("wm")

local M = {}

local OVERLAPPING = { stacked = true, maxed = true }
local ROW = "%-3s %-20s %-8s %-4s %-24s %-22s %s"
local APP_W, STATE_W, TITLE_W = 20, 24, 26

local function row(kind, text) return { kind = kind, text = text } end

local function frameText(f)
  if not f then return "" end
  return string.format("%dx%d@%d,%d", f.w, f.h, f.x, f.y)
end

local function offSlot(cur, want)
  if not want then return false end
  return math.abs(cur.x - want.x) > 1 or math.abs(cur.y - want.y) > 1
      or math.abs(cur.w - want.w) > 1 or math.abs(cur.h - want.h) > 1
end

local function zPositions()
  local pos = {}
  for i, win in ipairs(hs.window.orderedWindows()) do pos[win:id()] = i end
  return pos
end

local function appName(win)
  local app = win:application()
  return app and app:name() or "?"
end

-- Slot order is the intended z-order under stacked/maxed, so a slot sitting
-- in front of an earlier slot is one the engine keeps trying to re-raise.
-- Returns a state word plus the slots that break the ascent.
local function zOrderState(slots, zpos)
  local breaks, last, partial = {}, 0, false
  for slot, win in ipairs(slots) do
    local z = zpos[win:id()]
    if not z then
      partial = true
    else
      if z < last then breaks[slot] = true end
      last = math.max(last, z)
    end
  end
  if next(breaks) then return "MISMATCH", breaks end
  return partial and "partial" or "ok", breaks
end

local function tokens(parts)
  return table.concat(parts, " ")
end

local function slotRow(win, slot, wantFrame, ctx)
  local state = {}
  if win:id() == ctx.focusedId then state[#state + 1] = "focused" end
  if slot == 1 and ctx.layout then state[#state + 1] = "main" end
  if ctx.manual[win:id()] == false then state[#state + 1] = "tile:manual" end
  if offSlot(win:frame(), wantFrame) then state[#state + 1] = "off-slot" end
  if ctx.zBreaks[slot] then state[#state + 1] = "z-fight" end

  return row("slot", string.format(ROW,
    slot,
    windowops.truncate(appName(win), APP_W),
    win:id(),
    ctx.zpos[win:id()] or "-",
    windowops.truncate(tokens(state), STATE_W),
    frameText(win:frame()),
    windowops.truncate(win:title() or "", TITLE_W)))
end

-- Rows with no slot. A window that has no floating reason either lands here
-- because the focus list is built from the window filter's cache while slots
-- come from a live accessibility sweep — it is reachable but untiled.
local function floatRow(win, ctx)
  local reason = floating.reason(win, ctx.manual)
  local state = { reason and ("float:" .. reason) or "unmanaged" }
  if win:id() == ctx.focusedId then table.insert(state, 1, "focused") end

  return row("float", string.format(ROW,
    "~",
    windowops.truncate(appName(win), APP_W),
    win:id(),
    ctx.zpos[win:id()] or "-",
    windowops.truncate(tokens(state), STATE_W),
    frameText(win:frame()),
    windowops.truncate(win:title() or "", TITLE_W)))
end

local function monitorRows(entry, index, ctx)
  local screen, slots = entry.screen, entry.slots
  local wantFrames = entry.layout
      and layouts.frames(entry.layout, layouts.usableFrame(screen), math.max(#slots, 1))
      or {}

  local seen = {}
  for _, win in ipairs(slots) do seen[win:id()] = true end
  local floaters = {}
  for _, win in ipairs(entry.focusable) do
    if not seen[win:id()] then floaters[#floaters + 1] = win end
  end

  local header = string.format("MONITOR %d  %s  %s  layout=%s  slots=%d  float=%d",
    index, windowops.screenLabel(screen), screen:name(),
    entry.layout or "none", #slots, #floaters)

  local zBreaks = {}
  if entry.layout and OVERLAPPING[entry.layout] then
    local state, breaks = zOrderState(slots, ctx.zpos)
    zBreaks = breaks
    header = header .. "  z-order=" .. state
  end

  local rows = { row("monitor", header) }
  local screenCtx = {
    layout = entry.layout,
    manual = ctx.manual,
    zpos = ctx.zpos,
    focusedId = ctx.focusedId,
    zBreaks = zBreaks,
  }
  for slot, win in ipairs(slots) do
    rows[#rows + 1] = slotRow(win, slot, wantFrames[slot], screenCtx)
  end
  for _, win in ipairs(floaters) do
    rows[#rows + 1] = floatRow(win, screenCtx)
  end
  if #slots + #floaters == 0 then
    rows[#rows + 1] = row("float", string.format(ROW, "", "(no windows)", "", "", "", "", ""))
  end
  return rows
end

-- One flat list of rows, each tagged with a kind the renderer colors.
function M.rows()
  local state = wm.internals()
  local focused = hs.window.focusedWindow()
  local ctx = {
    manual = state.manual,
    zpos = zPositions(),
    focusedId = focused and focused:id(),
  }

  local rows = {
    row("title", string.format("WM DEBUG   suppressed=%s   focus=%s",
      state.suppressed and "yes" or "no",
      focused and (appName(focused) .. " #" .. focused:id()) or "none")),
    row("columns", string.format(ROW, "#", "APP", "ID", "Z", "STATE", "FRAME", "TITLE")),
  }
  for index, entry in ipairs(state.screens) do
    rows[#rows + 1] = row("gap", "")
    for _, r in ipairs(monitorRows(entry, index, ctx)) do rows[#rows + 1] = r end
  end
  return rows
end

return M
