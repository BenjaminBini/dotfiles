-- Hyper overlay: holding hyper with no key pressed reveals a French Mac (ISO)
-- keyboard centered on the screen, each app icon on its launch key; holding
-- hyper+shift puts the layout glyphs on their keys instead. The first key
-- press, bound or not, cancels the overlay for the rest of the hold.

local crt = require("crt")
local hyperkey = require("hyperkey")

local M = {}

-- The blurred backdrop is an NSVisualEffectView panel from the native module,
-- drawn under the canvas. Without it the panel tint alone stands in.
-- Build it with: native/build-hyperblur.sh
package.cpath = hs.configdir .. "/native/?.so;" .. package.cpath
local blurLoaded, blur = pcall(require, "hyperblur_native")
if not blurLoaded then
  hs.printf("hyperhint: native blur unavailable, using flat tint: %s", blur)
  blur = nil
end

local DELAY = 0.15
local FADE = 0.14

-- Sizes are the design's compact keyboard (40px pitch) times S; 1.45 gives
-- its large variant (58px pitch).
local S = 1.45
local U, G, PAD = 40 * S, 4 * S, 10 * S -- key pitch, gap, panel padding
local ROW_H, FN_H = 36 * S, 18 * S
local KEY_R, PANEL_R = 4 * S, 10 * S
-- Room around the panel for its drop shadow; the canvas is this much larger
-- than the panel on every side.
local SHADOW = 24 * S
local ICON = 26 * S
-- A hand-picked icon in icons/<bundle id>.png wins. Otherwise icons come from
-- this cache, where stripiconbg.py has removed flat colored tiles. Delete the
-- folder to refresh after an app changes its icon.
local ICON_OVERRIDES = hs.configdir .. "/icons"
local ICON_CACHE = os.getenv("HOME") .. "/Library/Caches/hyperhint"
local ICON_SRC_SIZE = 512
local GLYPH_W, GLYPH_H = 20 * S, 13 * S
local TEXT, TEXT_FN, TEXT_HYPER, TEXT_CYCLE = 9 * S, 7 * S, 10 * S, 16 * S
-- NSVisualEffectMaterial behind the panel. 6 popover: light darkening, colors
-- show through. 13 hudWindow: dense and dark. 5 menu and 11 sheet sit between.
local BLUR_MATERIAL = 6

local white = function(alpha) return { red = 1, green = 1, blue = 1, alpha = alpha } end
-- Flat dark palette: panel #1e1f24, keycaps #292a31, legends #65666b.
local hex = function(v, alpha)
  return { red = (v >> 16) / 255, green = ((v >> 8) & 0xff) / 255, blue = (v & 0xff) / 255, alpha = alpha or 1 }
end
local COLORS = {
  panel = hex(0x1e1f24, blur and 0.55 or 0.85),
  border = white(0.08),
  unmapped = white(0.06),
  keyBorder = white(0.05),
  legend = white(0.55),
  glyph = white(0.9),
  glyphDim = white(0.35),
  accent = { red = 0x3f / 255, green = 0x7b / 255, blue = 0xe0 / 255, alpha = 1 },
}

-- Keys are { label, width in U, sheet id }. The id defaults to the label; the
-- top row's symbols carry their digit, since shortcuts bind by physical key.
local function letters(s)
  local keys = {}
  for l in s:gmatch(".") do keys[#keys + 1] = { l, 1 } end
  return keys
end
local function row(...)
  local keys = {}
  for _, part in ipairs({ ... }) do
    if part[1] and type(part[1]) == "table" then
      for _, k in ipairs(part) do keys[#keys + 1] = k end
    else
      keys[#keys + 1] = part
    end
  end
  return keys
end
local function fnRow()
  local keys = { { "esc", 1 } }
  for i = 1, 12 do keys[#keys + 1] = { "F" .. i, (14.5 - 2) / 12 } end
  keys[#keys + 1] = { "", 1 }
  return keys
end

local ROWS = {
  { fn = true, keys = fnRow() },
  { keys = row({ "@", 1 }, { "&", 1, "1" }, { "é", 1, "2" }, { '"', 1, "3" }, { "'", 1, "4" },
    { "(", 1, "5" }, { "§", 1, "6" }, { "è", 1, "7" }, { "!", 1, "8" }, { "ç", 1, "9" },
    { "à", 1, "0" }, { ")", 1 }, { "-", 1 }, { "⌫", 1.5 }) },
  { keys = row({ "⇥", 1.25, "tab" }, letters("AZERTYUIOP"), { "^", 1 }, { "$", 1 }, { "↩", 1.25, enter = true }) },
  { keys = row({ "⇪", 1.5, hyper = true }, letters("QSDFGHJKLM"), { "ù", 1 }, { "`", 1 }) },
  { keys = row({ "⇧", 1.25, shift = true }, { "<", 1 }, letters("WXCVBN"), { ",", 1 }, { ";", 1 },
    { ":", 1 }, { "=", 1 }, { "⇧", 2.25, shift = true }) },
  { keys = row({ "fn", 1 }, { "⌃", 1 }, { "⌥", 1 }, { "⌘", 1.25 }, { "", 5, "space" }, { "⌘", 1.25 }, { "⌥", 1 },
    { "", 3, arrows = true }) },
}

local BOARD_W = 14.5 * U - G
local BOARD_H = FN_H + 5 * ROW_H + 5 * G
local W, H = BOARD_W + 2 * PAD, BOARD_H + 2 * PAD

-- Layout glyphs: window rectangles in 0..1 of the glyph box, drawn dim when
-- they sit behind another window.
local GLYPHS = {
  maxed = { { 0, 0, 1, 1 } },
  ["2-cols"] = { { 0, 0, 0.47, 1 }, { 0.53, 0, 0.47, 1 } },
  ["2-rows"] = { { 0, 0, 1, 0.45 }, { 0, 0.55, 1, 0.45 } },
  grid = {
    { 0, 0, 0.47, 0.45 }, { 0.53, 0, 0.47, 0.45 },
    { 0, 0.55, 0.47, 0.45 }, { 0.53, 0.55, 0.47, 0.45 },
  },
  stacked = { { 0, 0, 0.75, 0.8, dim = true }, { 0.25, 0.2, 0.75, 0.8 } },
  none = {
    { 0, 0.1, 0.4, 0.5, dim = true }, { 0.5, 0, 0.5, 0.45 },
    { 0.3, 0.55, 0.6, 0.45, dim = true },
  },
  -- Not a layout: the cheatsheet's key, two rows of keys over a space bar.
  keyboard = { { 0.2, 0.72, 0.6, 0.28 } },
}
for r = 0, 1 do
  for c = 0, 4 do
    GLYPHS.keyboard[#GLYPHS.keyboard + 1] = { c * 0.21, r * 0.36, 0.16, 0.28 }
  end
end

local sheets = {} -- mode -> key id -> { bundleID | layout }
local iconCache = {} -- bundleID -> hs.image (false = lookup failed)
local canvas, fadeTimer, showTimer, cancelled, shownMode, shownFrame, heldMode

local function icon(bundleID)
  if iconCache[bundleID] == nil then
    iconCache[bundleID] = hs.image.imageFromPath(ICON_OVERRIDES .. "/" .. bundleID .. ".png")
      or hs.image.imageFromPath(ICON_CACHE .. "/" .. bundleID .. ".png")
      or hs.image.imageFromAppBundle(bundleID) or false
  end
  return iconCache[bundleID] or nil
end

local function targetScreen()
  local focused = hs.window.focusedWindow()
  return (focused and focused:screen())
    or hs.mouse.getCurrentScreen()
    or hs.screen.mainScreen()
end

local function hide()
  if fadeTimer then fadeTimer:stop(); fadeTimer = nil end
  if canvas then canvas:delete(); canvas = nil end
  if blur then blur.hide() end
  shownMode, shownFrame = nil, nil
end

local function rect(x, y, w, h, color)
  return {
    type = "rectangle", action = "strokeAndFill", fillColor = color,
    strokeColor = COLORS.keyBorder, strokeWidth = 1,
    roundedRectRadii = { xRadius = KEY_R, yRadius = KEY_R },
    frame = { x = x, y = y, w = w, h = h },
  }
end

-- Text centered in the box: canvas text sits at the top of its frame, so the
-- frame is shifted down by half the space the line does not use.
local function text(x, y, w, h, str, size, color)
  return {
    type = "text", text = str, textSize = size, textColor = color, textAlignment = "center",
    frame = { x = x, y = y + (h - size * 1.25) / 2, w = w, h = size * 1.25 },
  }
end

-- Closed path through the corners `pts` ({ x, y, r }), each rounded by its
-- radius with one cubic per corner. A concave corner rounds the same way.
local KAPPA = 0.5523
local function roundedPath(pts, color)
  local coords = {}
  for i, p in ipairs(pts) do
    local prev, nxt = pts[(i - 2) % #pts + 1], pts[i % #pts + 1]
    local function toward(q)
      local dx, dy = q.x - p.x, q.y - p.y
      local len = math.sqrt(dx * dx + dy * dy)
      return p.x + dx / len * p.r, p.y + dy / len * p.r
    end
    local sx, sy = toward(prev)
    local ex, ey = toward(nxt)
    coords[#coords + 1] = { x = sx, y = sy }
    coords[#coords + 1] = {
      x = ex, y = ey,
      c1x = sx + (p.x - sx) * KAPPA, c1y = sy + (p.y - sy) * KAPPA,
      c2x = ex + (p.x - ex) * KAPPA, c2y = ey + (p.y - ey) * KAPPA,
    }
  end
  return {
    type = "segments", action = "strokeAndFill", fillColor = color,
    strokeColor = COLORS.keyBorder, strokeWidth = 1, closed = true, coordinates = coords,
  }
end

-- ISO Return: two rows tall, with a 0.25U notch cut from its bottom-left.
local function returnKey(x, y, w)
  local h, nx, ny = 2 * ROW_H + G, 0.25 * U, ROW_H
  return roundedPath({
    { x = x, y = y, r = KEY_R }, { x = x + w, y = y, r = KEY_R },
    { x = x + w, y = y + h, r = KEY_R }, { x = x + nx, y = y + h, r = KEY_R },
    { x = x + nx, y = y + ny, r = 3 * S }, { x = x, y = y + ny, r = KEY_R },
  }, COLORS.unmapped)
end

-- Inverted T of half-height keycaps: ◀ ▶ at the bottom, ▲ over ▼ between.
-- A bound arrow (ids left/up/down/right) is drawn bright.
local function arrowKeys(x, y, bound)
  local h = (ROW_H - G) / 2
  local w = U - G
  local els = {}
  for _, k in ipairs({ { 0, h + G, "◀", "left" }, { U, 0, "▲", "up" }, { U, h + G, "▼", "down" }, { 2 * U, h + G, "▶", "right" } }) do
    els[#els + 1] = rect(x + k[1], y + k[2], w, h, COLORS.unmapped)
    els[#els + 1] = text(x + k[1], y + k[2], w, h, k[3], TEXT, bound[k[4]] and COLORS.glyph or COLORS.legend)
  end
  return els
end

-- Monitor glyph: a screen outline on a stand, holding its label, or, when the
-- label is "pointer", a mouse pointer with an arrow coming in from the left.
local MON_W, MON_H, MON_STROKE, MON_R = 24 * S, 16 * S, 1.5 * S, 2 * S
local NECK_W, NECK_H, BASE_W, BASE_H = 3 * S, 3 * S, 11 * S, 1.5 * S
local POINTER_H, POINTER_SHIFT = 11 * S, 4 * S
-- Arrow outline from its tip, in units of its height.
local POINTER = { { 0, 0 }, { 0, 0.8 }, { 0.2, 0.62 }, { 0.33, 0.92 }, { 0.45, 0.87 }, { 0.32, 0.58 }, { 0.58, 0.58 } }
-- Incoming arrow: how far its tail starts outside the screen, the gap left
-- before the pointer, and the length of its head's strokes.
local ARROW_OUT, ARROW_GAP, ARROW_HEAD = 10 * S, 2 * S, 3 * S

local function polyline(points)
  local coords = {}
  for _, p in ipairs(points) do coords[#coords + 1] = { x = p[1], y = p[2] } end
  return {
    type = "segments", action = "stroke", strokeColor = COLORS.glyph, strokeWidth = MON_STROKE,
    strokeCapStyle = "round", strokeJoinStyle = "round", closed = false, coordinates = coords,
  }
end

local function monitorElements(x, y, w, h, label)
  local cx = x + w / 2
  local mx, my = cx - MON_W / 2, y + (h - (MON_H + NECK_H + BASE_H)) / 2
  local els = {
    {
      type = "rectangle", action = "stroke", strokeColor = COLORS.glyph, strokeWidth = MON_STROKE,
      roundedRectRadii = { xRadius = MON_R, yRadius = MON_R },
      frame = { x = mx, y = my, w = MON_W, h = MON_H },
    },
    {
      type = "rectangle", action = "fill", fillColor = COLORS.glyph,
      frame = { x = cx - NECK_W / 2, y = my + MON_H, w = NECK_W, h = NECK_H },
    },
    {
      type = "rectangle", action = "fill", fillColor = COLORS.glyph,
      roundedRectRadii = { xRadius = BASE_H / 2, yRadius = BASE_H / 2 },
      frame = { x = cx - BASE_W / 2, y = my + MON_H + NECK_H, w = BASE_W, h = BASE_H },
    },
  }
  if label ~= "pointer" then
    els[#els + 1] = text(mx, my, MON_W, MON_H, label, TEXT, COLORS.glyph)
    return els
  end
  local px, py = cx - 0.25 * POINTER_H + POINTER_SHIFT, my + (MON_H - POINTER_H) / 2
  local coords = {}
  for _, p in ipairs(POINTER) do
    coords[#coords + 1] = { x = px + p[1] * POINTER_H, y = py + p[2] * POINTER_H }
  end
  els[#els + 1] = { type = "segments", action = "fill", fillColor = COLORS.glyph, closed = true, coordinates = coords }
  local tip, ay = px - ARROW_GAP, my + MON_H / 2
  els[#els + 1] = polyline({ { mx - ARROW_OUT, ay }, { tip, ay } })
  els[#els + 1] = polyline({ { tip - ARROW_HEAD, ay - ARROW_HEAD }, { tip, ay }, { tip - ARROW_HEAD, ay + ARROW_HEAD } })
  return els
end

-- What sits on a bound key: the app icon, the layout glyph, the monitor
-- glyph, or a text glyph for shortcuts that have none of those (window
-- cycling, cheatsheet...).
local function contentElements(x, y, w, h, entry)
  if entry.monitor then return monitorElements(x, y, w, h, entry.monitor) end
  if entry.glyph then
    return { text(x, y, w, h, entry.glyph, TEXT_CYCLE, COLORS.glyph) }
  end
  local glyph = entry.layout and GLYPHS[entry.layout]
  if glyph then
    local els = {}
    local bx, by = x + (w - GLYPH_W) / 2, y + (h - GLYPH_H) / 2
    for _, cell in ipairs(glyph) do
      els[#els + 1] = {
        type = "rectangle", action = "fill",
        fillColor = cell.dim and COLORS.glyphDim or COLORS.glyph,
        frame = { x = bx + cell[1] * GLYPH_W, y = by + cell[2] * GLYPH_H, w = cell[3] * GLYPH_W, h = cell[4] * GLYPH_H },
      }
    end
    return els
  end
  local image = entry.bundleID and icon(entry.bundleID)
  if not image then return {} end
  return { {
    type = "image", image = image, imageScaling = "scaleToFit",
    frame = { x = x + (w - ICON) / 2, y = y + (h - ICON) / 2, w = ICON, h = ICON },
  } }
end

local function keyElements(x, y, w, h, key, bound, fn, shiftHeld)
  local entry = bound[key[3] or key[1]]
  if key.arrows then return arrowKeys(x, y, bound) end
  if key.enter then return { returnKey(x, y, w) } end
  if key.hyper or (key.shift and shiftHeld) then
    return { rect(x, y, w, h, COLORS.accent), text(x, y, w, h, key[1], TEXT_HYPER, white(1)) }
  end
  if entry then
    local els = { rect(x, y, w, h, COLORS.unmapped) }
    for _, el in ipairs(contentElements(x, y, w, h, entry)) do els[#els + 1] = el end
    return els
  end
  return { rect(x, y, w, h, COLORS.unmapped), text(x, y, w, h, key[1], fn and TEXT_FN or TEXT, COLORS.legend) }
end

local function fadeIn(c)
  local start = hs.timer.secondsSinceEpoch()
  fadeTimer = hs.timer.doEvery(1 / 60, function()
    local t = math.min((hs.timer.secondsSinceEpoch() - start) / FADE, 1)
    local a = 1 - (1 - t) ^ 2
    c:alpha(a)
    if blur then blur.alpha(a) end
    if t >= 1 then fadeTimer:stop(); fadeTimer = nil end
  end)
end

-- swap replaces the visible sheet in place: the old canvas and the blurred
-- backdrop stay up until the new canvas is drawn over them, with no fade-in.
local function show(which, swap)
  local bound = sheets[which]
  if not bound or not next(bound) then return hide() end
  local frame = swap and shownFrame
  if not frame then
    local screen = targetScreen()
    if not screen then return end
    frame = crt.centerFrame(screen, W + 2 * SHADOW, H + 2 * SHADOW)
    if blur then blur.show(frame.x + SHADOW, frame.y + SHADOW, W, H, PANEL_R, BLUR_MATERIAL) end
  end
  local previous = canvas
  canvas = hs.canvas.new(frame)
  local els = { {
    type = "rectangle", action = "strokeAndFill",
    fillColor = COLORS.panel, strokeColor = COLORS.border, strokeWidth = 1,
    roundedRectRadii = { xRadius = PANEL_R, yRadius = PANEL_R },
    frame = { x = SHADOW, y = SHADOW, w = W, h = H },
    withShadow = true,
    shadow = { blurRadius = 16 * S, color = { red = 0, green = 0, blue = 0, alpha = 0.55 }, offset = { h = -6 * S, w = 0 } },
  } }

  local y = PAD + SHADOW
  for _, r in ipairs(ROWS) do
    local h = r.fn and FN_H or ROW_H
    local x = PAD + SHADOW
    for _, key in ipairs(r.keys) do
      local w = key[2] * U - G
      for _, el in ipairs(keyElements(x, y, w, h, key, bound, r.fn, which == "shift")) do
        els[#els + 1] = el
      end
      x = x + key[2] * U
    end
    y = y + h + G
  end

  canvas:appendElements(table.unpack(els))
  canvas:level(hs.canvas.windowLevels.overlay)
  canvas:behavior({ "canJoinAllSpaces", "stationary" })
  canvas:alpha(swap and 1 or 0)
  canvas:show()
  if previous then previous:delete() end
  if fadeTimer then fadeTimer:stop(); fadeTimer = nil end
  if swap then
    if blur then blur.alpha(1) end
  else
    fadeIn(canvas)
  end
  shownMode, shownFrame = which, frame
end

-- Called on any key press while hyper is held (bound shortcuts call it too):
-- a press means the user already knows the key they want, so the overlay
-- stays down until the hold ends.
function M.cancel()
  cancelled = true
  hide()
end

-- Hold events come from hyperkey's tap, so a release and the next press arrive
-- in order even when the main thread stalls between them. Drawing runs on a
-- timer, outside the tap.
local function onHyper(kind, shift)
  if kind == "key" then return M.cancel() end
  if showTimer then showTimer:stop(); showTimer = nil end
  if kind == "up" then
    heldMode = nil
    return hide()
  end
  if kind == "down" then cancelled = false end
  local current = shift and "shift" or "plain"
  if current == heldMode then return end
  -- Adding or dropping shift swaps sheets in place while the overlay is up.
  -- Before it shows, the new sheet waits out its own delay instead. A key
  -- pressed earlier in the hold keeps the overlay down either way.
  local swap = shownMode ~= nil
  heldMode = current
  if not swap then hide() end
  showTimer = hs.timer.doAfter(swap and 0 or DELAY, function()
    showTimer = nil
    if not cancelled and heldMode then show(heldMode, swap) end
  end)
end

-- Saves each app's icon the cache lacks, then hands the batch to
-- stripiconbg.py off the main thread. Until it finishes, icon() falls back to
-- the bundle icon; the cache is re-read once the script exits.
local function buildIconCache(sheet)
  hs.fs.mkdir(ICON_CACHE)
  local pending = 0
  for _, entry in pairs(sheet) do
    local bundleID = entry.bundleID
    if bundleID and not hs.fs.attributes(ICON_CACHE .. "/" .. bundleID .. ".png") then
      local image = hs.image.imageFromAppBundle(bundleID)
      -- size() with absolute=true returns a copy holding a bitmap at that size.
      image = image and image:size({ w = ICON_SRC_SIZE, h = ICON_SRC_SIZE }, true)
      if image and image:saveToFile(ICON_CACHE .. "/" .. bundleID .. ".src.png") then pending = pending + 1 end
    end
  end
  if pending == 0 then return end
  -- Hammerspoon's own PATH has no Homebrew, so python3 is the login shell's.
  local python = hs.execute("command -v python3", true):gsub("%s+$", "")
  if python == "" then
    hs.printf("hyperhint: python3 not found, icons keep their tiles")
    return
  end
  hs.task.new(python, function(code, _, stderr)
    if code ~= 0 then hs.printf("hyperhint: icon cache failed (%d): %s", code, stderr) end
    iconCache = {}
  end, { hs.configdir .. "/stripiconbg.py", ICON_CACHE }):start()
end

-- apps: key -> bundle id, the same table the app shortcuts are bound from;
-- they go on the plain sheet. plain / shift: extra rows for each sheet, each
-- { key, layout | glyph | monitor | bundleID } where layout names one of the
-- GLYPHS above, glyph is a short string drawn on the key, monitor is the label
-- drawn in a monitor outline ("pointer" draws an arrow pointer), and bundleID
-- shows that app's icon for a shortcut bound outside this config. Keys must
-- match a key id in ROWS.
function M.start(apps, plain, shift)
  hide()

  sheets = { plain = {}, shift = {} }
  for key, bundleID in pairs(apps) do sheets.plain[key] = { bundleID = bundleID } end
  for _, r in ipairs(plain) do sheets.plain[r.key] = r end
  for _, r in ipairs(shift) do sheets.shift[r.key] = r end
  buildIconCache(sheets.plain)
  hyperkey.watch(onHyper)
end

return M
