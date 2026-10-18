local test = dofile((debug.getinfo(1, "S").source:match("^@(.*/)") or "./")
  .. "support/harness.lua")

local pressed
local listed
local cacheCalls = 0
local hiddenCalls = 0
local allWindowsCalls = 0
local targetWindow

local targetApp = {
  pid = function() return 100 end,
  name = function() return "Target" end,
  isHidden = function()
    hiddenCalls = hiddenCalls + 1
    return false
  end,
  allWindows = function()
    allWindowsCalls = allWindowsCalls + 1
    return { targetWindow }
  end,
}
local otherApp = { pid = function() return 200 end }
targetWindow = {
  application = function() return targetApp end,
  isStandard = function() return true end,
  isMinimized = function() return false end,
}
local otherWindow = { application = function() return otherApp end }

test.stubModules({
  cycle = {
    isActive = function() return false end,
    press = function(opts)
      listed = opts.list()
      return listed[1]
    end,
  },
  hyperhint = { cancel = function() end },
  iconflash = { flash = function() end },
  launchbar = { cancel = function() end },
  recency = {
    visibleWindows = function()
      cacheCalls = cacheCalls + 1
      return { targetWindow, otherWindow }
    end,
    sort = function(wins) return wins end,
  },
  windowops = { launchOrFocus = function() end },
})

hs = {
  application = {
    get = function() return targetApp end,
  },
  hotkey = {
    bind = function(_, _, pressedfn) pressed = pressedfn end,
  },
}

local appfocus = test.load("appfocus.lua")
appfocus.bind({ "cmd", "alt", "ctrl" }, "A", "target.bundle", false)
pressed()

assert(cacheCalls == 1, "app shortcut did not read the cached window list")
assert(hiddenCalls == 0, "app shortcut synchronously queried the app hidden state")
assert(allWindowsCalls == 0, "app shortcut synchronously queried every app window")
assert(#listed == 1 and listed[1] == targetWindow,
  "app shortcut did not restrict cached windows to the target app")

print("PASS: app shortcut builds its list from the window-filter cache")
