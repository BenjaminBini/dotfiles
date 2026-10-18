-- Toggleable live view of the window manager's internal state, drawn on the
-- monitor the mouse was on when it opened. Purely a renderer — wmdebug builds
-- the rows.

local crt = require("crt")
local wmdebug = require("wmdebug")

local M = {}

local canvas, timer, lastText, lastScreen, panelScreen

local TEXT_SIZE = 12
local CHAR_W = TEXT_SIZE * 0.62 -- Menlo advance width
local ROW_H = 18
local PAD_X, PAD_Y = 16, 12
local FOOTER_H = 22
local REFRESH_SECS = 1

local COLOR = {
  title = crt.colors.bright,
  columns = crt.colors.dim,
  monitor = crt.colors.bright,
  group = { red = 0.36, green = 0.82, blue = 0.40, alpha = 0.92 },
  window = crt.colors.text,
  float = crt.colors.dim,
  gap = crt.colors.dim,
  warning = { red = 1.0, green = 0.68, blue = 0.18, alpha = 1 },
  footer = { red = 0.16, green = 0.58, blue = 0.18, alpha = 1 },
}

local FILL = {
  panel = { red = 0, green = 0.015, blue = 0.005, alpha = 0.97 },
  header = { red = 0.01, green = 0.13, blue = 0.035, alpha = 0.92 },
  monitor = { red = 0.01, green = 0.08, blue = 0.025, alpha = 0.90 },
  group = { red = 0.02, green = 0.12, blue = 0.035, alpha = 0.52 },
  focused = { red = 0.05, green = 0.27, blue = 0.08, alpha = 0.30 },
  warning = { red = 0.24, green = 0.10, blue = 0.01, alpha = 0.42 },
}

local STROKE = { red = 0.15, green = 0.75, blue = 0.20, alpha = 0.52 }
local SOFT_GLOW = {
  blurRadius = 3,
  color = { red = 0.2, green = 1.0, blue = 0.3, alpha = 0.42 },
  offset = { h = 0, w = 0 },
}

local function hide()
  if timer then timer:stop(); timer = nil end
  if canvas then canvas:delete(); canvas = nil end
  lastText, lastScreen, panelScreen = nil, nil, nil
end

-- The panel belongs to the monitor it opened on and stays there for as long as
-- it is up: refreshes redraw in place, so moving the mouse to another monitor
-- leaves it where you were reading it.
local function pin()
  panelScreen = hs.mouse.getCurrentScreen() or hs.screen.mainScreen()
end

-- A pinned monitor that gets disconnected can no longer be drawn on.
local function isLive(screen)
  local uuid = screen and screen:getUUID()
  if not uuid then return false end
  for _, candidate in ipairs(hs.screen.allScreens()) do
    if candidate:getUUID() == uuid then return true end
  end
  return false
end

local function widest(rows)
  local w = 0
  for _, row in ipairs(rows) do w = math.max(w, #row.text) end
  return w
end

-- A panel taller than its screen loses rows; say so rather than cut silently.
local function clamp(rows, maxRows)
  if #rows <= maxRows or maxRows < 1 then return rows end
  local kept = {}
  for i = 1, maxRows - 1 do kept[i] = rows[i] end
  kept[maxRows] = {
    kind = "columns",
    text = string.format("... %d more rows (too tall for this screen)", #rows - maxRows + 1),
  }
  return kept
end

local function build(rows, screen)
  local w = math.min(math.ceil(widest(rows) * CHAR_W) + 2 * PAD_X, screen:frame().w - 40)
  local h = #rows * ROW_H + 2 * PAD_Y + FOOTER_H
  local c = hs.canvas.new(crt.panelFrame(screen, w, h))

  -- One batched appendElements call: appending element-by-element crosses the
  -- Lua/ObjC bridge per element and makes each refresh visibly slow.
  local els = {
    {
      type = "rectangle",
      action = "strokeAndFill",
      fillColor = FILL.panel,
      strokeColor = STROKE,
      strokeWidth = 1,
      roundedRectRadii = { xRadius = 10, yRadius = 10 },
    },
    {
      type = "rectangle",
      action = "fill",
      frame = { x = 10, y = 5, w = w - 20, h = 2 },
      fillColor = crt.colors.bright,
      roundedRectRadii = { xRadius = 1, yRadius = 1 },
    },
  }
  for i, row in ipairs(rows) do
    local y = PAD_Y + (i - 1) * ROW_H
    local rowFill
    if row.warning then
      rowFill = FILL.warning
    elseif row.focused then
      rowFill = FILL.focused
    elseif row.kind == "title" then
      rowFill = FILL.header
    elseif row.kind == "monitor" then
      rowFill = FILL.monitor
    elseif row.kind == "group" then
      rowFill = FILL.group
    end

    if rowFill then
      els[#els + 1] = {
        type = "rectangle",
        action = "fill",
        frame = { x = 8, y = y - 1, w = w - 16, h = ROW_H },
        fillColor = rowFill,
        roundedRectRadii = { xRadius = row.kind == "title" and 6 or 3, yRadius = row.kind == "title" and 6 or 3 },
      }
    end
    if row.warning then
      els[#els + 1] = {
        type = "rectangle",
        action = "fill",
        frame = { x = 8, y = y + 2, w = 3, h = ROW_H - 6 },
        fillColor = COLOR.warning,
        roundedRectRadii = { xRadius = 1.5, yRadius = 1.5 },
      }
    end
    if row.text ~= "" then
      els[#els + 1] = {
        type = "text",
        text = row.text,
        textSize = row.kind == "title" and TEXT_SIZE + 1 or TEXT_SIZE,
        textFont = (row.kind == "title" or row.kind == "monitor" or row.kind == "group")
            and "Menlo-Bold" or crt.font,
        textColor = row.warning and COLOR.warning or COLOR[row.kind] or crt.colors.text,
        textLineBreak = "truncateTail",
        withShadow = true,
        shadow = (row.warning or row.focused) and SOFT_GLOW or crt.glow,
        frame = { x = PAD_X, y = y, w = w - 2 * PAD_X, h = ROW_H },
      }
    end
    if row.kind == "columns" then
      els[#els + 1] = {
        type = "rectangle",
        action = "fill",
        frame = { x = PAD_X, y = y + ROW_H - 2, w = w - 2 * PAD_X, h = 0.5 },
        fillColor = STROKE,
      }
    end
  end

  local footerY = PAD_Y + #rows * ROW_H + 3
  els[#els + 1] = {
    type = "text",
    text = string.format("LIVE · %ds refresh · pinned %s · Hyper+⇧+D close", REFRESH_SECS, screen:name()),
    textSize = 10,
    textFont = crt.font,
    textColor = COLOR.footer,
    textLineBreak = "truncateTail",
    frame = { x = PAD_X, y = footerY, w = w - 2 * PAD_X, h = FOOTER_H - 3 },
  }
  for _, el in ipairs(crt.scanlineElements(w, h)) do els[#els + 1] = el end

  c:appendElements(table.unpack(els))
  c:level(hs.canvas.windowLevels.overlay)
  c:show()
  return c
end

local function render()
  if not isLive(panelScreen) then pin() end
  local screen = panelScreen
  local maxRows = math.floor((crt.panelMaxHeight(screen) - 2 * PAD_Y - FOOTER_H) / ROW_H)
  local rows = clamp(wmdebug.rows(), maxRows)

  local texts = {}
  for i, row in ipairs(rows) do texts[i] = row.text end
  local text = table.concat(texts, "\n")

  -- Rebuilding an unchanged panel every second flickers the scanline raster.
  local screenID = screen:getUUID()
  if canvas and text == lastText and screenID == lastScreen then return end
  lastText, lastScreen = text, screenID

  local previous = canvas
  canvas = build(rows, screen)
  if previous then previous:delete() end
end

function M.toggle()
  if canvas then
    hide()
    return
  end
  pin()
  render()
  timer = hs.timer.doEvery(REFRESH_SECS, render)
end

return M
