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
-- by what is on screen, so the icon says where you landed.
--
-- The flash draws after the focus, never before: focusing across apps and
-- displays blocks the Lua main thread for ~250ms, and a canvas animation
-- started ahead of it loses those frames — it appears already half-played and
-- stutters through what is left of its run.
function M.focus(win, opts)
  local function announce()
    if opts and opts.flash then iconflash.flashWindow(win) end
  end

  if native then
    local app = win:application()
    if app then
      windowops.log("focus", win, "windowserver", "method=windowserver")
      local ok, err = native.focus(app:pid(), win:id())
      if ok then
        windowops.raise(win, "complete-windowserver-focus")
        announce()
        return true
      end
      hs.printf("windowfocus: native focus failed, using public API fallback: %s", err)
    end
  end

  -- Public Hammerspoon focus activates the app's remembered window first;
  -- becomeMain() corrects the target but may produce a visible intermediate.
  windowops.focus(win, "windowserver-fallback")
  windowops.becomeMain(win, "correct-windowserver-fallback-target")
  announce()
  return false
end

return M
