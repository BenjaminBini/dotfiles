-- Window-management indicators (CONTEXT.md in hammerspoon/):
--  - one item per display showing its layout (always visible; ▢ = free-form),
--    fed by the wm_layout_change event with LAYOUT_<arrangement-id>=<name>
--  - one item on the active display showing whether the focused window
--    floats, fed by wm_float_change with FLOAT=float|tile|none

local sbar = require("sketchybar")
local colors = require("colors")

local HS_BIN = "/opt/homebrew/bin/hs"
local MAX_DISPLAYS = 4

local ICONS = {
  ["none"] = "▢",
  ["2-cols"] = "◫",
  ["2-rows"] = "⊟",
  ["grid"] = "⊞",
  ["stacked"] = "▤",
  ["maxed"] = "▣",
}

local GREY, ORANGE, WHITE = colors.status.idle, colors.status.warn, colors.status.text

local NERD_FONT = "FiraCode Nerd Font Mono"
local FLOAT_ICON = "\u{f24d}" -- nf-fa-clone: two offset squares
local TILE_ICON = "\u{f2d0}" -- nf-fa-window_maximize: single window frame

sbar.add("event", "wm_layout_change")
sbar.add("event", "wm_float_change")

for i = 1, MAX_DISPLAYS do
  local item = sbar.add("item", "wm_layout." .. i, {
    position = "left",
    display = i,
    updates = true,
    icon = { drawing = false },
    label = { string = ICONS["none"], font = { size = 19.0 }, color = GREY },
  })
  item:subscribe("wm_layout_change", function(env)
    local name = env["LAYOUT_" .. i] or "none"
    item:set({
      label = {
        string = ICONS[name] or ICONS["none"],
        color = name == "none" and GREY or WHITE,
      },
    })
  end)
end

local float = sbar.add("item", "wm_float", {
  position = "left",
  display = "active",
  updates = true,
  drawing = false,
  icon = { drawing = false },
  label = { font = { family = NERD_FONT, size = 17.0 } },
})
float:subscribe("wm_float_change", function(env)
  if env.FLOAT == "float" then
    float:set({ label = { string = FLOAT_ICON, color = ORANGE }, drawing = true })
  elseif env.FLOAT == "tile" then
    float:set({ label = { string = TILE_ICON, color = GREY }, drawing = true })
  else
    float:set({ drawing = false })
  end
end)

-- Pull the current state once the bar is up.
sbar.exec(HS_BIN .. " -c 'require(\"wm\").sketchybarSync()' >/dev/null 2>&1 &")
