package.path = "./?.lua;" .. package.path
local floating = require("floating")

local function win(o)
  return {
    id = function() return o.id or 1 end,
    title = function() return o.title or "Doc" end,
    isStandard = function() return o.standard ~= false end,
    isMaximizable = function() return o.max ~= false end,
    application = function() return { bundleID = function() return o.bundle or "x" end } end,
  }
end

assert(floating.reason(win({}), {}) == nil)
assert(floating.reason(win({ standard = false }), {}) == "non-standard")
assert(floating.reason(win({ title = "Preferences" }), {}) == "settings")
assert(floating.reason(win({ title = "iTerm2 Settings" }), {}) == "settings")
assert(floating.reason(win({ title = "Préférences Système" }), {}) == "settings")
assert(floating.reason(win({ title = "Réglages" }), {}) == "settings")
assert(floating.reason(win({ max = false }), {}) == "fixed-size")
assert(floating.reason(win({ max = nil }), {}) == nil)
-- settings windows can be forced into the layout, fixed-size ones cannot
assert(floating.reason(win({ title = "Settings", id = 7 }), { [7] = false }) == nil)
assert(floating.reason(win({ max = false, id = 8 }), { [8] = false }) == "fixed-size")
assert(floating.canToggle(win({ title = "Settings" })))
assert(not floating.canToggle(win({ max = false })))
print("ok")
