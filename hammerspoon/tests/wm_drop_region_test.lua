local test = dofile((debug.getinfo(1, "S").source:match("^@(.*/)") or "./")
  .. "support/harness.lua")
local callbacks = {}
local visible, screens = {}, {}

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
  local function withCenter(value)
    value.center = { x = value.x + value.w / 2, y = value.y + value.h / 2 }
    return value
  end
  current = withCenter(current)
  return {
    id = function() return id end,
    screen = function() return screen end,
    application = function() return app end,
    isStandard = function() return true end,
    isMinimized = function() return false end,
    frame = function() return current end,
    setFrameForTest = function(nextFrame) current = withCenter(nextFrame) end,
  }
end

local initial = splitFrames(2, 2)
local first = window(1, initial[1])
local second = window(2, initial[2])
local third = window(3, initial[3])
local fourth = window(4, initial[4])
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
  recency = { visibleWindows = function() return visible end },
  windowops = {
    setFrame = function(win, frame) win.setFrameForTest(frame) end,
  },
})

hs = test.hs({
  settings = {
    get = function(key)
      if key == "wm.slotState" then
        return {
          order = { ["screen-1"] = { 1, 2, 3, 4 } },
          split = { ["screen-1"] = 2 },
        }
      end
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
          if type(events) == "string" then callbacks[events] = fn end
        end,
      }
    end },
  },
})

local wm = test.load("wm.lua")
wm.start()

screens = { screen }
first.setFrameForTest({ x = 600, y = 200, w = 300, h = 300 })
callbacks.windowMoved(first)

local state = wm.internals().screens[1]
assert(state.split == 1, "dragged window did not cross the durable region boundary")
assert(second:frame().x == 0, "an unrelated window crossed out of region 1")
assert(first:frame().x == 510 and third:frame().x == 510 and fourth:frame().x == 510,
  "region 2 did not absorb the dragged window without moving its residents")

print("PASS: drop targeting moves only the dragged window across regions")
