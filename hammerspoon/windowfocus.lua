-- Exact cross-app window focus, matching AltTab's WindowServer strategy.
-- Build the native module with: native/build-windowfocus.sh

local M = {}
local windowops = require("windowops")

package.cpath = hs.configdir .. "/native/?.so;" .. package.cpath
local loaded, native = pcall(require, "windowfocus_native")
if not loaded then
  hs.printf("windowfocus: native module unavailable, using public API fallback: %s", native)
end

function M.focus(win)
  if native then
    local app = win:application()
    if app then
      windowops.log("focus", win, "windowserver", "method=windowserver")
      local ok, err = native.focus(app:pid(), win:id())
      if ok then
        windowops.raise(win, "complete-windowserver-focus")
        return true
      end
      hs.printf("windowfocus: native focus failed, using public API fallback: %s", err)
    end
  end

  -- Public Hammerspoon focus activates the app's remembered window first;
  -- becomeMain() corrects the target but may produce a visible intermediate.
  windowops.focus(win, "windowserver-fallback")
  windowops.becomeMain(win, "correct-windowserver-fallback-target")
  return false
end

return M
