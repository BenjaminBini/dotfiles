local test = dofile((debug.getinfo(1, "S").source:match("^@(.*/)") or "./")
  .. "support/harness.lua")
local layouts = test.load("layouts.lua")

local sf = { x = 0, y = 0, w = 1000, h = 800 }

local before = layouts.splitFrames("2-cols", sf, 1, 3)
local after = layouts.splitFrames("2-cols", sf, 1, 4)
assert(before[1].x == after[1].x and before[1].y == after[1].y
    and before[1].w == after[1].w and before[1].h == after[1].h,
  "resizing region 2 changed a region 1 frame")
for i = 2, #after do
  assert(after[i].x > after[1].x, "a region 2 frame crossed into region 1")
end

local one = layouts.frames("2-cols", sf, 1)
local regions = layouts.regions("2-cols", sf)
assert(one[1].x == regions[1].x and one[1].w == regions[1].w,
  "a single window did not leave the second region empty")

local rows = layouts.splitFrames("2-rows", sf, 2, 1)
assert(rows[1].y == rows[2].y and rows[3].y > rows[1].y,
  "2-rows did not preserve its top/bottom region boundary")

print("PASS: split layout frames preserve durable region membership")
