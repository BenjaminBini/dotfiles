-- Live modifier-key overlay. Raw flags name the physical side of each key when
-- the flag source reports it, so each held key gets its own cell even when both
-- sides of one modifier are down.
-- Build the native module with: native/build-modifierdisplay.sh

local crt = require("crt")

local M = {}

package.cpath = hs.configdir .. "/native/?.so;" .. package.cpath
local loaded, native = pcall(require, "modifierdisplay_native")
if not loaded then
  hs.printf("modifierdisplay: native module unavailable, using public API fallback: %s", native)
  native = nil
end

local canvas, poll, screenWatcher
local lastRawFlags = 0
local lastText, lastScreen
local heldScreen -- pinned for as long as any modifier stays down

local POLL_INTERVAL = 1 / 30
local TEXT_SIZE = 28
local CELL_W = 56
local PAD_X, PAD_Y = 10, 8
local TOP_MARGIN, RIGHT_MARGIN = 20, 20

-- Ordered roughly as the keys appear from the outside of the keyboard toward
-- the space bar, then back out along the right side. Right-side keys draw in
-- amber rather than green, so the two sides read apart without a letter.
local SIDED_MODIFIERS = {
  { label = "⌃", mask = "deviceLeftControl" },
  { label = "⌥", mask = "deviceLeftAlternate" },
  { label = "⇧", mask = "deviceLeftShift" },
  { label = "⌘", mask = "deviceLeftCommand" },
  { label = "⌘", mask = "deviceRightCommand", right = true },
  { label = "⇧", mask = "deviceRightShift", right = true },
  { label = "⌥", mask = "deviceRightAlternate", right = true },
  { label = "⌃", mask = "deviceRightControl", right = true },
}

local AMBER = { red = 1.0, green = 0.72, blue = 0.2, alpha = 1 }
local AMBER_GLOW = {
  blurRadius = 6,
  color = { red = 1.0, green = 0.65, blue = 0.15, alpha = 0.85 },
  offset = { h = 0, w = 0 },
}

-- A modifier can be held with no side bit set: synthesized flags (a remapper's
-- hyper) and the flag-state poll carry only the generic bits. Each entry pairs
-- a generic bit with the side bits that, when present, already put a cell up
-- for that modifier. FN has no sided form.
local GENERIC_MODIFIERS = {
  { label = "⌃", mask = "control", leftMask = "deviceLeftControl", rightMask = "deviceRightControl" },
  { label = "⌥", mask = "alternate", leftMask = "deviceLeftAlternate", rightMask = "deviceRightAlternate" },
  { label = "⇧", mask = "shift", leftMask = "deviceLeftShift", rightMask = "deviceRightShift" },
  { label = "⌘", mask = "command", leftMask = "deviceLeftCommand", rightMask = "deviceRightCommand" },
  { label = "FN", mask = "secondaryFn" },
}

-- One cell per physical key when the flags carry side bits, plus one cell for
-- each modifier whose generic bit is set with neither side bit — a physical
-- shift and a synthesized hyper held together each keep their cells.
local function activeLabels(rawFlags)
  local masks = hs.eventtap.event.rawFlagMasks
  local labels = {}
  for _, modifier in ipairs(SIDED_MODIFIERS) do
    local mask = masks[modifier.mask]
    if mask and rawFlags & mask ~= 0 then
      labels[#labels + 1] = { label = modifier.label, right = modifier.right }
    end
  end
  for _, modifier in ipairs(GENERIC_MODIFIERS) do
    local generic = masks[modifier.mask]
    local sided = (masks[modifier.leftMask or false] or 0) | (masks[modifier.rightMask or false] or 0)
    if generic and rawFlags & generic ~= 0 and rawFlags & sided == 0 then
      labels[#labels + 1] = { label = modifier.label }
    end
  end
  return labels
end

local function targetScreen()
  local focused = hs.window.focusedWindow()
  return (focused and focused:screen())
    or hs.mouse.getCurrentScreen()
    or hs.screen.mainScreen()
end

local function screenID(screen)
  return screen and screen:getUUID() or nil
end

local function hide()
  if canvas then canvas:delete(); canvas = nil end
  lastText, lastScreen, heldScreen = nil, nil, nil
end

local function render(rawFlags)
  lastRawFlags = rawFlags
  local labels = activeLabels(rawFlags)
  if #labels == 0 then
    hide()
    return
  end

  -- The overlay pins to the screen the hold starts on: asking which window is
  -- focused is an accessibility round-trip, and a hold that steps through
  -- windows would otherwise pay for one on every modifier transition.
  local screen = heldScreen or targetScreen()
  if not screen then return end
  heldScreen = screen

  local parts = {}
  for i, entry in ipairs(labels) do
    parts[i] = (entry.right and "R" or "") .. entry.label
  end
  local text = table.concat(parts, " ")
  local id = screenID(screen)
  if text == lastText and id == lastScreen then return end

  local w = #labels * CELL_W + 2 * PAD_X
  local h = TEXT_SIZE + 2 * PAD_Y + 4
  local sf = screen:frame()
  local nextCanvas = hs.canvas.new({
    x = sf.x + sf.w - w - RIGHT_MARGIN,
    y = sf.y + TOP_MARGIN,
    w = w,
    h = h,
  })

  local elements = { crt.panelElement() }
  for i, entry in ipairs(labels) do
    elements[#elements + 1] = {
      type = "text",
      text = entry.label,
      textSize = TEXT_SIZE,
      textFont = crt.font,
      textColor = entry.right and AMBER or crt.colors.bright,
      textAlignment = "center",
      withShadow = true,
      shadow = entry.right and AMBER_GLOW or crt.glow,
      frame = {
        x = PAD_X + (i - 1) * CELL_W,
        y = PAD_Y,
        w = CELL_W,
        h = TEXT_SIZE + 6,
      },
    }
  end
  for _, element in ipairs(crt.scanlineElements(w, h)) do
    elements[#elements + 1] = element
  end

  nextCanvas:appendElements(table.unpack(elements))
  nextCanvas:level(hs.canvas.windowLevels.overlay)
  nextCanvas:behavior({ "canJoinAllSpaces", "stationary" })
  nextCanvas:show()

  local previous = canvas
  canvas = nextCanvas
  lastText, lastScreen = text, id
  if previous then previous:delete() end
end

local function currentRawFlags()
  local flags = hs.eventtap.checkKeyboardModifiers(true)
  return flags._raw or 0
end

local function stop()
  if native then native.stop() end
  if poll then poll:stop(); poll = nil end
  if screenWatcher then screenWatcher:stop(); screenWatcher = nil end
  lastRawFlags = 0
  hide()
end

-- The native module owns a listen-only tap on its own thread, which reads the
-- physical side of each key without joining the chain every key event passes
-- through. The fallback polls the current flag state instead: an `hs.eventtap` is
-- one the system waits on, and one that stalls — this config blocks the main
-- thread for ~250ms per cross-app focus — delays that chain for every other
-- listener, including the remapper that synthesizes hyper. A modifier release
-- lost that way leaves the key down for the window server, which then reads
-- plain clicks as secondary clicks. Polling costs the side of each key, since
-- that is carried by events rather than by the flag state.
function M.start()
  stop()

  if native then
    local ok, err = native.start()
    if ok then return end
    hs.printf("modifierdisplay: native start failed, using public API fallback: %s", err)
  end

  poll = hs.timer.doEvery(POLL_INTERVAL, function()
    local raw = currentRawFlags()
    if raw ~= lastRawFlags then render(raw) end
  end)
  screenWatcher = hs.screen.watcher.new(function()
    -- A display can keep its UUID while its frame changes.
    lastScreen, heldScreen = nil, nil
    if lastRawFlags ~= 0 then render(lastRawFlags) end
  end):start()
  render(currentRawFlags())
end

return M
