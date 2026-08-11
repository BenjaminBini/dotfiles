-- Decides which windows are exempt from layouts.
-- A window floats if: manually toggled, non-standard (dialogs, palettes,
-- settings sheets — same heuristic AeroSpace uses), its app is on the
-- known-floating list, or it's a picture-in-picture player.

local M = {}

-- Apps whose windows always float. Extend freely; find a bundle id with:
--   osascript -e 'id of app "Name"'
M.apps = {
  ["com.apple.systempreferences"] = true,
  ["com.apple.calculator"] = true,
  ["com.apple.archiveutility"] = true,
  ["org.pqrs.Karabiner-Elements.Settings"] = true,
  ["com.raycast.macos"] = true,
}

-- Why a window floats, as a short label, or nil when it tiles.
-- manual: winId -> true (forced float) / false (forced tile), overrides all.
function M.reason(win, manual)
  local forced = manual[win:id()]
  if forced ~= nil then return forced and "manual" or nil end
  if not win:isStandard() then return "non-standard" end
  local app = win:application()
  if app and M.apps[app:bundleID()] then return "app-list" end
  local title = win:title() or ""
  if title:match("[Pp]icture.in.[Pp]icture") then return "pip" end
  return nil
end

function M.isFloating(win, manual)
  return M.reason(win, manual) ~= nil
end

return M
