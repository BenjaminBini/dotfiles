-- Hold-session for cycling shortcuts (see CONTEXT.md, "Quick press" /
-- "Reveal"). Every press focuses immediately; the list overlay reveals only
-- once hyper has been held past the delay, or on the second press of the
-- same hold. Releasing hyper ends the session and commits recency.

local overlay = require("overlay")
local recency = require("recency")
local windowfocus = require("windowfocus")

local M = {}

local REVEAL_DELAY = 0.35
local FOCUS_DELAY = 0.03

local session -- { key, mods, title, wins, items, idx, presses, revealed, flash, flashed, timer, tap, focusTimer }

local iconCache = {} -- bundleID -> hs.image (false = lookup failed)

local function appIcon(win)
  local app = win:application()
  local bid = app and app:bundleID()
  if not bid then return nil end
  if iconCache[bid] == nil then
    iconCache[bid] = hs.image.imageFromAppBundle(bid) or false
  end
  return iconCache[bid] or nil
end

-- Focus is coalesced behind a tiny defer: a cross-app focus takes 100-300ms
-- of accessibility work, and doing it synchronously per press makes rapid
-- steps queue behind each other. Stepping faster than the defer only
-- focuses the window you land on.
local function flushFocus(s)
  if s.focusTimer then s.focusTimer:stop(); s.focusTimer = nil end
  local w = s.wins[s.idx]
  if not w then return end
  -- In a session that flashes, only the focus that opens it does: it announces
  -- the app you jumped to. Steps within the same hold are already announced by
  -- the list overlay, so a flash per step is just noise.
  local flash = s.flash and not s.flashed
  s.flashed = true
  pcall(function() windowfocus.focus(w, { flash = flash }) end)
end

local function endSession()
  if not session then return end
  local s = session
  session = nil
  if s.timer then s.timer:stop() end
  if s.tap then s.tap:stop() end
  if s.focusTimer then flushFocus(s) end
  overlay.hide()
  recency.commit(s.wins[s.idx])
end

local function stillHeld(mods)
  local flags = hs.eventtap.checkKeyboardModifiers()
  for _, m in ipairs(mods) do
    if not flags[m] then return false end
  end
  return true
end

-- The release eventtap can miss a release that happens before it starts
-- (a very fast press), so re-check the modifiers before revealing.
local function reveal()
  if not session then return end
  if not stillHeld(session.mods) then
    endSession()
    return
  end
  session.revealed = true
  overlay.show(session.title, session.items, session.idx, session.screen)
end

-- Fires while hyper is held: reveals the list, unless this session reveals
-- only on a second press — then it just keeps watching for a release the
-- eventtap might have missed.
local function onHoldTimer()
  if not session then return end
  if not stillHeld(session.mods) then
    endSession()
    return
  end
  if session.revealOnHold then
    reveal()
  else
    session.timer = hs.timer.doAfter(REVEAL_DELAY, onHoldTimer)
  end
end

local function watchRelease(mods)
  return hs.eventtap.new({ hs.eventtap.event.types.flagsChanged }, function(e)
    local flags = e:getFlags()
    for _, m in ipairs(mods) do
      if not flags[m] then
        endSession()
        break
      end
    end
    return false
  end):start()
end

local function currentIndex(wins)
  local focused = hs.window.focusedWindow()
  for i, w in ipairs(wins) do
    if focused and w:id() == focused:id() then return i end
  end
  return 0
end

local function startSession(opts)
  local wins = opts.list()
  if #wins == 0 then return end

  recency.freeze()
  -- The overlay pins to the screen the user is on when the session starts.
  local focused = hs.window.focusedWindow()
  local screen = focused and focused:screen() or hs.mouse.getCurrentScreen()
  local items = {}
  for i, w in ipairs(wins) do
    items[i] = { text = opts.label(w), icon = appIcon(w) }
  end
  session = {
    key = opts.key,
    mods = opts.mods,
    screen = screen,
    title = opts.title,
    wins = wins,
    items = items,
    idx = currentIndex(wins),
    presses = 0,
    revealed = false,
    flash = opts.flash == true,
    revealOnHold = opts.revealOnHold ~= false,
    tap = watchRelease(opts.mods),
    timer = hs.timer.doAfter(REVEAL_DELAY, onHoldTimer),
  }
end

-- True while a session for this key is running — callers can then press()
-- with only { key, mods, delta } and skip building title/list/label.
function M.isActive(key)
  return session ~= nil and session.key == key
end

-- opts: key (session identity), mods, title, list() -> windows (frozen at
-- session start), label(win) -> string, delta (default 1), revealOnHold
-- (default true; false = the list reveals only on a second press, never
-- from just holding), flash (default false; true flashes the app icon on the
-- focus that opens the session). list() runs only when the session starts.
-- Returns the window stepped to (nil when there was nothing to cycle) and
-- whether the list is revealed.
function M.press(opts)
  if session and session.key ~= opts.key then endSession() end
  if not session then startSession(opts) end
  if not session then return nil end

  session.presses = session.presses + 1
  session.idx = ((session.idx - 1 + (opts.delta or 1)) % #session.wins) + 1
  if not session.focusTimer then
    local s = session
    s.focusTimer = hs.timer.doAfter(FOCUS_DELAY, function()
      if session == s then flushFocus(s) else s.focusTimer = nil end
    end)
  end

  local win = session.wins[session.idx]
  if session.revealed then
    overlay.setActive(session.idx)
  elseif session.presses >= 2 then
    reveal() -- may end the session if the modifiers are already up
  end
  return win, session ~= nil and session.revealed or false
end

return M
