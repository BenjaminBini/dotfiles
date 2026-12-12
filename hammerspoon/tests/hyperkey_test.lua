local source = debug.getinfo(1, "S").source
local testDir = source:match("^@(.*/)") or "./"
package.path = testDir .. "../?.lua;" .. package.path

local callback
local command
local usedUserShell
local posted = {}
local stopped = false
local tick
local f18Down = true

package.preload.stallprobe = function()
  return { wrap = function(_, fn) return fn end, start = function() end }
end
package.preload.wakeguard = function()
  return {
    quiet = function() return false end,
    onSettled = function() end,
    start = function() end,
  }
end

package.preload.keystate_native = function()
  return { isDown = function(key) return key == 79 and f18Down end }
end

hs = {
  configdir = testDir .. "..",
  timer = {
    doEvery = function(_, fn)
      tick = fn
      return { stop = function() tick = nil end }
    end,
  },
  execute = function(value, withUserEnvironment)
    command = value
    usedUserShell = withUserEnvironment
    return "", true
  end,
  printf = function() end,
  keycodes = { map = { f18 = 79, ctrl = 59, alt = 58, cmd = 55 } },
  eventtap = {
    event = {
      types = { keyDown = 10, keyUp = 11, flagsChanged = 12 },
      newKeyEvent = function(key, down)
        return {
          key = key,
          down = down,
          setFlags = function(self, flags)
            self.flags = flags
            return self
          end,
          post = function()
            posted[#posted + 1] = { key = key, down = down }
          end,
        }
      end,
    },
    new = function(_, fn)
      callback = fn
      return {
        start = function(self) return self end,
        stop = function() stopped = true end,
      }
    end,
  },
}

local hyperkey = dofile(testDir .. "../hyperkey.lua")
hyperkey.start()

assert(command:find("0x700000039", 1, true), "Caps Lock source mapping is missing")
assert(command:find("0x70000006D", 1, true), "F18 destination mapping is missing")
assert(not usedUserShell, "hidutil JSON must not pass through the login shell twice")

local function event(kind, key, flags)
  return {
    getType = function() return kind end,
    getKeyCode = function() return key end,
    getFlags = function() return flags or {} end,
    setFlags = function(self, value) self.flags = value end,
  }
end

local consumed, downEvents = callback(event(10, 79))
assert(consumed == true, "F18 down must be consumed")
assert(hyperkey.isHeld(), "Hyper should be held after F18 down")
assert(#downEvents == 3, "Hyper down should replace F18 with three modifiers")
assert(downEvents[1].key == 59 and downEvents[1].down == true, "Control must go down first")
assert(downEvents[2].key == 58 and downEvents[2].down == true, "Option must go down second")
assert(downEvents[3].key == 55 and downEvents[3].down == true, "Command must go down last")
assert(downEvents[1].flags.ctrl and not downEvents[1].flags.alt, "Control event flags are not cumulative")
assert(downEvents[2].flags.ctrl and downEvents[2].flags.alt, "Option event flags are not cumulative")
assert(downEvents[3].flags.ctrl and downEvents[3].flags.alt and downEvents[3].flags.cmd,
  "Command event must carry the complete Hyper chord")

local _, repeatEvents = callback(event(10, 79))
assert(#repeatEvents == 0, "F18 auto-repeat must not repost modifiers")
local letter = event(10, 0, { shift = true })
assert(callback(letter) == false, "ordinary keys must pass through")
assert(letter.flags.cmd and letter.flags.alt and letter.flags.ctrl and letter.flags.shift,
  "keys pressed during Hyper must carry the chord plus physical Shift")

local released, upEvents = callback(event(11, 79))
assert(released == true, "F18 up must be consumed")
assert(not hyperkey.isHeld(), "Hyper should be released after F18 up")
assert(#upEvents == 3, "Hyper up should replace F18 with three releases")
assert(upEvents[1].key == 55 and upEvents[1].down == false, "Command must release first")
assert(upEvents[2].key == 58 and upEvents[2].down == false, "Option must release second")
assert(upEvents[3].key == 59 and upEvents[3].down == false, "Control must release last")
assert(not next(upEvents[3].flags), "final release must clear the synthetic modifiers")

local idle = event(10, 0)
callback(idle)
assert(idle.flags == nil, "keys pressed without Hyper must keep their flags")

local _, shiftedDown = callback(event(10, 79, { shift = true }))
assert(shiftedDown[3].flags.shift, "physical Shift must survive Hyper down")
local _, shiftedUp = callback(event(11, 79, { shift = true }))
assert(shiftedUp[3].flags.shift and not shiftedUp[3].flags.ctrl,
  "Hyper release must preserve physical Shift")

local seen = {}
hyperkey.watch(function(kind, shift) seen[#seen + 1] = kind .. (shift and "+shift" or "") end)
callback(event(10, 79))
callback(event(12, 56, { shift = true }))
callback(event(10, 0))
callback(event(11, 0))
callback(event(11, 79))
callback(event(10, 0))
assert(table.concat(seen, " ") == "down mods+shift key up",
  "listener must see the hold in order, and nothing once hyper is up")

hyperkey.watch(function() error("listener bug") end)
local swallowed, chord = callback(event(10, 79))
assert(swallowed == true and #chord == 3, "a failing listener must not break the F18 swap")
callback(event(11, 79))
hyperkey.watch(nil)

callback(event(10, 79))
assert(tick, "holding Hyper must watch the physical key")
tick(); tick()
assert(hyperkey.isHeld(), "Hyper must stay held while F18 is physically down")
f18Down = false
local before = #posted
tick()
assert(hyperkey.isHeld(), "one miss can be a release queued behind a stall")
tick()
assert(not hyperkey.isHeld(), "a release the tap never saw must still drop Hyper")
assert(#posted == before + 3, "a missed release must post all three modifier releases")
assert(not tick, "the watchdog must stop once Hyper is up")
f18Down = true
posted = {}

f18Down = false
callback(event(10, 79))
assert(hyperkey.isHeld() and not tick, "an F18 the HID state never saw down must not arm the watchdog")
callback(event(11, 79))
f18Down = true
posted = {}

callback(event(10, 79))
hyperkey.stop()
assert(stopped, "event tap was not stopped")
assert(#posted == 3, "stopping while held must release all modifiers")

print("PASS: F18 drives a balanced Hyper modifier chord")
