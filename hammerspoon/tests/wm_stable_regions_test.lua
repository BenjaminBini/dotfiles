local test = dofile((debug.getinfo(1, "S").source:match("^@(.*/)") or "./")
  .. "support/harness.lua")
local callbacks = {}
local visible, screens = {}, {}
local frameChanges = {}

local screen = {
  getUUID = function() return "screen-1" end,
  frame = function() return { x = 0, y = 0, w = 1000, h = 800 } end,
}

local app = { isHidden = function() return false end }

local function splitFrames(firstCount, secondCount)
  local frames, gap, colW = {}, 20, 490
  local function append(count, x)
    if count == 0 then return end
    local cellH = (800 - (count - 1) * gap) / count
    for i = 1, count do
      frames[#frames + 1] = { x = x, y = (i - 1) * (cellH + gap), w = colW, h = cellH }
    end
  end
  append(firstCount, 0)
  append(secondCount, 510)
  return frames
end

local function window(id, frame)
  local current = frame
  return {
    id = function() return id end,
    screen = function() return screen end,
    application = function() return app end,
    isStandard = function() return true end,
    isMinimized = function() return false end,
    frame = function() return current end,
    setFrameForTest = function(nextFrame) current = nextFrame end,
  }
end

local initial = splitFrames(1, 3)
local first = window(1, initial[1])
local second = window(2, initial[2])
local third = window(3, initial[3])
local fourth = window(4, initial[4])
local added = window(5, { x = 600, y = 200, w = 300, h = 300 })
visible = { first, second, third, fourth }

test.stubModules({
  layouts = {
    isSplit = function(name) return name == "2-cols" end,
    usableFrame = function() return { x = 0, y = 0, w = 1000, h = 800 } end,
    frames = function(_, _, count)
      local firstCount = math.ceil(count / 2)
      return splitFrames(firstCount, count - firstCount)
    end,
    splitFrames = function(_, _, firstCount, secondCount)
      return splitFrames(firstCount, secondCount)
    end,
    regions = function()
      return {
        { x = 0, y = 0, w = 490, h = 800 },
        { x = 510, y = 0, w = 490, h = 800 },
      }
    end,
  },
  windowops = {
    setFrame = function(win, frame)
      frameChanges[#frameChanges + 1] = { id = win:id(), frame = frame }
      win.setFrameForTest(frame)
    end,
  },
})

hs = test.hs({
  settings = {
    get = function(key)
      if key == "wm.slotState" then
        return {
          order = { ["screen-1"] = { 1, 2, 3, 4 } },
          split = { ["screen-1"] = 1 },
        }
      end
      if key == "wm.slotOrder" then return { ["screen-1"] = { 1, 2, 3, 4 } } end
      if key == "wm.monitorLayouts" then return { ["screen-1"] = "2-cols" } end
      return {}
    end,
    set = function() end,
  },
  screen = { allScreens = function() return screens end },
  mouse = { getCurrentScreen = function() return screen end },
  window = {
    focusedWindow = function() return first end,
    visibleWindows = function() return visible end,
    filter = { new = function()
      return {
        subscribe = function(_, events, fn)
          if type(events) == "string" then
            callbacks[events] = fn
          else
            for _, event in ipairs(events) do callbacks[event] = fn end
          end
        end,
      }
    end },
  },
})

local wm = test.load("wm.lua")
wm.start()

screens = { screen }
visible[#visible + 1] = added
callbacks.windowCreated(added)

for _, change in ipairs(frameChanges) do
  if change.id ~= 5 then
    assert(change.frame.x == 510,
      "adding a window moved an existing window into the other region")
  end
end
assert(second:frame().x == 510 and third:frame().x == 510 and fourth:frame().x == 510,
  "existing windows did not retain their region membership")

print("PASS: additions resize one region without rebalancing other windows")
