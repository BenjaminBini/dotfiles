local source = debug.getinfo(1, "S").source
local supportDir = source:match("^@(.*/)") or "./"

local M = {}

local function merge(base, overrides)
  for key, value in pairs(overrides or {}) do
    if type(value) == "table" and type(base[key]) == "table" then
      merge(base[key], value)
    else
      base[key] = value
    end
  end
  return base
end

function M.stubModules(overrides)
  local modules = {
    floating = { isFloating = function() return false end },
    cycle = { isActive = function() return false end },
    recency = {
      visibleWindows = function()
        if hs.window.visibleWindows then return hs.window.visibleWindows() end
        local win = hs.window.focusedWindow and hs.window.focusedWindow()
        return win and { win } or {}
      end,
    },
    toast = {},
    windowfocus = {},
    windowops = {},
    stallprobe = {
      wrap = function(_, fn) return fn end,
      start = function() end,
    },
    wakeguard = {
      quiet = function() return false end,
      onSettled = function() end,
      start = function() end,
    },
  }

  for name, module in pairs(overrides or {}) do modules[name] = module end
  modules.windowanim = modules.windowanim or {
    apply = function(changes, duration, reason)
      for _, change in ipairs(changes) do
        if modules.windowops.setFrame then
          modules.windowops.setFrame(
            change.win, change.frame, duration, reason, change.before)
        end
      end
      return true
    end,
  }
  for name, module in pairs(modules) do
    package.loaded[name] = nil
    package.preload[name] = function() return module end
  end
end

function M.hs(overrides)
  return merge({
    settings = {
      get = function() return {} end,
      set = function() end,
    },
    timer = {
      secondsSinceEpoch = function() return 0 end,
      doAfter = function()
        return { stop = function() end }
      end,
    },
    screen = { allScreens = function() return {} end },
    window = {
      filter = {
        new = function()
          return { subscribe = function() end }
        end,
      },
    },
    eventtap = {
      event = { types = { leftMouseDragged = 1, leftMouseUp = 2 } },
      new = function()
        return { start = function() end }
      end,
    },
    execute = function() return "" end,
    printf = function() end,
    task = {
      new = function()
        return { start = function() return true end }
      end,
    },
    json = { decode = function() return nil end },
  }, overrides)
end

function M.load(filename)
  local rootDir = supportDir .. "../../"
  package.path = rootDir .. "?.lua;" .. package.path
  return dofile(rootDir .. filename)
end

return M
