local rootDir = (debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "../"
package.path = rootDir .. "?.lua;" .. package.path

local screen = {
  name = function() return "Test Display" end,
  frame = function() return { x = 0, y = 0, w = 1200, h = 800 } end,
}

local app = { name = function() return "Test App" end }

local function window(id)
  return {
    id = function() return id end,
    application = function() return app end,
    frame = function() return { x = 0, y = 0, w = 100, h = 100 } end,
    title = function() return "Window " .. id end,
  }
end

local first, second, third, floating = window(1), window(2), window(3), window(4)

package.loaded.floating = nil
package.preload.floating = function()
  return { reason = function(win) return win == floating and "manual" or nil end }
end
package.loaded.layouts = nil
package.preload.layouts = function()
  return {
    isSplit = function(name) return name == "2-cols" end,
    usableFrame = function(target) return target:frame() end,
    splitFrames = function()
      return {
        { x = 0, y = 0, w = 600, h = 800 },
        { x = 600, y = 0, w = 600, h = 400 },
        { x = 600, y = 400, w = 600, h = 400 },
      }
    end,
  }
end
package.loaded.windowops = nil
package.preload.windowops = function()
  return {
    screenLabel = function() return "main" end,
    truncate = function(value) return value end,
  }
end
package.loaded.wm = nil
package.preload.wm = function()
  return {
    internals = function()
      return {
        manual = { [4] = true },
        suppressed = false,
        screens = {
          {
            screen = screen,
            layout = "2-cols",
            split = 1,
            slots = { first, second, third },
            focusable = { first, second, third, floating },
          },
        },
      }
    end,
  }
end

hs = { window = { focusedWindow = function() return second end } }

local rows = dofile(rootDir .. "wmdebug.lua").rows()

local expected = {
  "title", "columns", "gap", "monitor",
  "group", "window", "group", "window", "window", "group", "float",
}
assert(#rows == #expected, "unexpected number of debug rows")
for index, kind in ipairs(expected) do
  assert(rows[index].kind == kind,
    string.format("row %d should be %s, got %s", index, kind, rows[index].kind))
end

assert(rows[5].text:find("SLOT 1", 1, true), "slot 1 group should be labeled")
assert(rows[5].text:find("1 window", 1, true), "slot 1 should show its window count")
assert(rows[7].text:find("SLOT 2", 1, true), "slot 2 group should be labeled")
assert(rows[7].text:find("2 windows", 1, true), "slot 2 should show its window count")
assert(rows[10].text:find("FLOATING", 1, true), "floating windows should have their own group")
assert(rows[10].text:find("no slot", 1, true), "floating group should say it has no slot")

print("PASS: debug panel groups windows by slot without redundant positions")
