-- Toggleable live view of the window manager's internal state, drawn on the
-- monitor under the mouse. Purely a renderer — wmdebug builds the rows.

local crt = require("crt")
local wmdebug = require("wmdebug")

local M = {}

local canvas, timer, lastText, lastScreen

local TEXT_SIZE = 12
local CHAR_W = TEXT_SIZE * 0.62 -- Menlo advance width
local ROW_H = 16
local PAD = 14
local REFRESH_SECS = 1

local COLOR = {
  title = crt.colors.bright,
  columns = crt.colors.dim,
  monitor = crt.colors.bright,
  slot = crt.colors.text,
  float = crt.colors.dim,
  gap = crt.colors.dim,
}

local function hide()
  if timer then timer:stop(); timer = nil end
  if canvas then canvas:delete(); canvas = nil end
  lastText, lastScreen = nil, nil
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
  local w = math.min(math.ceil(widest(rows) * CHAR_W) + 2 * PAD, screen:frame().w - 40)
  local h = #rows * ROW_H + 2 * PAD
  local c = hs.canvas.new(crt.panelFrame(screen, w, h))

  -- One batched appendElements call: appending element-by-element crosses the
  -- Lua/ObjC bridge per element and makes each refresh visibly slow.
  local els = { crt.panelElement() }
  for i, row in ipairs(rows) do
    if row.text ~= "" then
      els[#els + 1] = {
        type = "text",
        text = row.text,
        textSize = TEXT_SIZE,
        textFont = crt.font,
        textColor = COLOR[row.kind] or crt.colors.text,
        withShadow = true,
        shadow = crt.glow,
        frame = { x = PAD, y = PAD + (i - 1) * ROW_H, w = w - 2 * PAD, h = ROW_H },
      }
    end
  end
  for _, el in ipairs(crt.scanlineElements(w, h)) do els[#els + 1] = el end

  c:appendElements(table.unpack(els))
  c:level(hs.canvas.windowLevels.overlay)
  c:show()
  return c
end

local function render()
  local screen = hs.mouse.getCurrentScreen() or hs.screen.mainScreen()
  local rows = clamp(wmdebug.rows(), math.floor((crt.panelMaxHeight(screen) - 2 * PAD) / ROW_H))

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
  render()
  timer = hs.timer.doEvery(REFRESH_SECS, render)
end

return M
