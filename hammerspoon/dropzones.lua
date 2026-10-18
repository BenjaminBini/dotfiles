-- Empty split-layout regions, rendered as click-through frosted panels. The
-- native path uses NSVisualEffectView; canvas is a translucent fallback only.

local M = {}

local native
if hs.configdir then
  package.cpath = hs.configdir .. "/native/?.so;" .. package.cpath
  local loaded, module = pcall(require, "dropzones_native")
  if loaded then
    native = module
  else
    hs.printf("dropzones: native module unavailable, using canvas fallback: %s", module)
  end
end

local byScreen, canvases = {}, {}

local function allZones()
  local zones = {}
  for _, screenZones in pairs(byScreen) do
    for _, zone in ipairs(screenZones) do zones[#zones + 1] = zone end
  end
  return zones
end

local function clearCanvases()
  for _, canvas in ipairs(canvases) do canvas:delete() end
  canvases = {}
end

local function canvasFallback(zones)
  clearCanvases()
  if not hs.canvas then return end
  for _, zone in ipairs(zones) do
    local canvas = hs.canvas.new(zone)
    local elements = {
      {
        type = "rectangle",
        action = "strokeAndFill",
        fillColor = { white = 0.82, alpha = 0.16 },
        strokeColor = { red = 0.3, green = 1.0, blue = 0.38, alpha = 0.70 },
        strokeWidth = 1.5,
        roundedRectRadii = { xRadius = 14, yRadius = 14 },
      },
      {
        type = "text",
        text = zone.label or "DROP HERE",
        textFont = "Menlo-Bold",
        textSize = 13,
        textAlignment = "center",
        textColor = { red = 0.35, green = 1.0, blue = 0.42, alpha = 0.82 },
        frame = { x = 0, y = zone.h / 2 - 10, w = zone.w, h = 20 },
      },
    }
    canvas:appendElements(table.unpack(elements))
    canvas:level(hs.canvas.windowLevels.overlay)
    canvas:behavior({ "canJoinAllSpaces", "stationary" })
    canvas:show()
    canvases[#canvases + 1] = canvas
  end
end

local function render()
  local zones = allZones()
  if native then
    local ok, err = native.set(zones)
    if ok then clearCanvases(); return end
    hs.printf("dropzones: native render failed, using canvas fallback: %s", err)
  end
  canvasFallback(zones)
end

function M.set(screenID, zones)
  byScreen[screenID] = zones
  render()
end

function M.hide()
  byScreen = {}
  if native then native.hide() end
  clearCanvases()
end

return M
