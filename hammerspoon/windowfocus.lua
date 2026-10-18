-- Exact cross-app window focus, matching AltTab's WindowServer strategy.
-- Build the native module with: native/build-windowfocus.sh

local M = {}
local iconflash = require("iconflash")
local windowops = require("windowops")

package.cpath = hs.configdir .. "/native/?.so;" .. package.cpath
local loaded, native = pcall(require, "windowfocus_native")
if not loaded then
  hs.printf("windowfocus: native module unavailable, using public API fallback: %s", native)
end

-- Exact focus for every path that needs one: app shortcuts, window cycling,
-- the SketchyBar strip, monitor focus.
--
-- opts: flash (default false) announces the target with its app icon. Only the
-- app shortcuts ask for it — they jump somewhere named by a letter rather than
-- by what is on screen, so the icon says where you landed. reason identifies
-- the user action in the operation log.
--
-- The flash draws after the focus: it announces a jump that has already landed.
function M.focus(win, opts)
  local reason = opts and opts.reason or "window-focus"

  -- A minimized window cannot take focus; restore it first.
  if win:isMinimized() then win:unminimize() end

  local function announce()
    if opts and opts.flash then iconflash.flashWindow(win) end
  end

  if native then
    local app = win:application()
    if app then
      windowops.log("focus", win, reason, "method=windowserver")
      local ok, err = native.focus(app:pid(), win:id())
      if ok then
        -- The raise is what brings the window in front of its siblings: the
        -- WindowServer sequence above gives it focus, which is not the same
        -- thing. The native raise hands it to a serial thread and returns, so
        -- an app still servicing its own activation cannot stall this one.
        local raised, raiseError = native.raise(app:pid(), win:id())
        if raised then
          windowops.log("raise", win, "complete-" .. reason, "method=async")
        else
          hs.printf("windowfocus: native raise failed, using public API fallback: %s", raiseError)
          windowops.raise(win, "complete-" .. reason)
        end
        announce()
        return true
      end
      hs.printf("windowfocus: native focus failed, using public API fallback: %s", err)
    end
  end

  -- Public Hammerspoon focus activates the app's remembered window first;
  -- becomeMain() corrects the target but may produce a visible intermediate.
  windowops.focus(win, reason .. "-fallback")
  windowops.becomeMain(win, "correct-" .. reason .. "-target")
  announce()
  return false
end

return M
