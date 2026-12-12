-- Main-thread stall probe. A heartbeat timer notices when the main thread was
-- blocked; wrapped callbacks are timed so a stall can name its cause. Lines go
-- to the Console and to LOG_PATH, which survives a crash or forced reboot.
local M = {}

local HEARTBEAT = 0.25
local STALL_MS = 250 -- heartbeat lateness logged as a stall
local SLOW_MS = 50 -- wrapped callback duration logged as slow
local LOG_PATH = os.getenv("HOME") .. "/Library/Logs/hammerspoon-stalls.log"

local file = io.open(LOG_PATH, "a")
if not file then hs.printf("stallprobe: cannot open %s, Console only", LOG_PATH) end

local heartbeat, lastBeat
-- Slowest wrapped callback since the previous beat.
local slowest = { label = nil, ms = 0 }

local function nowMs() return hs.timer.absoluteTime() / 1e6 end

local function log(fmt, ...)
  local line = os.date("%Y-%m-%d %H:%M:%S ") .. string.format(fmt, ...)
  hs.printf("[stall] %s", line)
  if file then
    file:write(line, "\n")
    file:flush()
  end
end

-- ponytail: attributes only wrapped callbacks; a stall with "unwrapped" means
-- hs.window.filter internals or another module, wrap more entry points then.
function M.wrap(label, fn)
  return function(...)
    local started = nowMs()
    local results = table.pack(pcall(fn, ...))
    local ms = nowMs() - started
    if ms > slowest.ms then slowest.label, slowest.ms = label, ms end
    if ms >= SLOW_MS then log("slow %s %.0fms", label, ms) end
    if not results[1] then error(results[2], 0) end
    return table.unpack(results, 2, results.n)
  end
end

local function beat()
  local now = nowMs()
  local late = now - lastBeat - HEARTBEAT * 1000
  lastBeat = now
  if late >= STALL_MS then
    if slowest.label then
      log("stall %.0fms, slowest wrapped: %s %.0fms", late, slowest.label, slowest.ms)
    else
      log("stall %.0fms, unwrapped", late)
    end
  end
  slowest.label, slowest.ms = nil, 0
end

function M.start()
  lastBeat = nowMs()
  heartbeat = hs.timer.doEvery(HEARTBEAT, beat)
end

return M
