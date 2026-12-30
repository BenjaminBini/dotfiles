-- Decides which windows are exempt from layouts.
-- A window floats if: manually toggled, non-standard (dialogs, palettes,
-- sheets), titled as a preferences/settings window, not resizable (modal
-- panels, About boxes), its app is on the known-floating list, or it's a
-- picture-in-picture player.

local M = {}

-- Apps whose windows always float. Extend freely; find a bundle id with:
--   osascript -e 'id of app "Name"'
M.apps = {
  ["com.apple.systempreferences"] = true,
  ["com.apple.calculator"] = true,
  ["com.apple.archiveutility"] = true,
  ["org.pqrs.Karabiner-Elements.Settings"] = true,
  ["com.raycast.macos"] = true,
  ["com.abueammar.tinycast.beta"] = true,
}

local function isPictureInPicture(title)
  return title:match("[Pp]icture.in.[Pp]icture") ~= nil
end

-- Preferences/settings windows are usually AXStandardWindow, so only the
-- title gives them away. English and French spellings.
local SETTINGS_TITLES = { "[Pp]references", "[Ss]ettings", "[Pp]r.-f.-rences", "[Rr].-glages" }

local function isSettings(title)
  for _, pattern in ipairs(SETTINGS_TITLES) do
    if title:match(pattern) then return true end
  end
  return false
end

-- A window with no zoom button or a disabled one cannot be resized to a slot:
-- modal panels, About boxes, login sheets, Electron dialogs. Standard windows
-- with a working zoom button keep tiling.
local function isFixedSize(win)
  return not win:isMaximizable()
end

-- Why a window floats without a manual override. Dialogs, palettes, fixed-size
-- windows, and apps on the permanent list cannot be tiled; PiP and settings
-- windows are the intrinsic floaters the user may explicitly opt into the layout.
function M.intrinsicReason(win)
  local app = win:application()
  if app and M.apps[app:bundleID()] then return "app-list" end
  -- One accessibility read serves both title checks.
  local title = win:title() or ""
  if isPictureInPicture(title) then return "pip" end
  if not win:isStandard() then return "non-standard" end
  if isSettings(title) then return "settings" end
  if isFixedSize(win) then return "fixed-size" end
  return nil
end

local TOGGLEABLE = { pip = true, settings = true }

function M.canToggle(win)
  local intrinsic = M.intrinsicReason(win)
  return intrinsic == nil or TOGGLEABLE[intrinsic] == true
end

-- Why a window floats, as a short label, or nil when it tiles.
-- manual: winId -> true (forced float) / false (forced tile). Overrides are
-- honored only for ordinary windows and PiP, never for permanent floaters.
function M.reason(win, manual)
  local intrinsic = M.intrinsicReason(win)
  if intrinsic == nil or TOGGLEABLE[intrinsic] then
    local forced = manual[win:id()]
    if forced ~= nil then return forced and "manual" or nil end
  end
  return intrinsic
end

function M.isFloating(win, manual)
  return M.reason(win, manual) ~= nil
end

return M
