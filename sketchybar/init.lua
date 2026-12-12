local logger = require("logger")

logger.info("Starting sketchybar configurations")

-- Add the sketchybar module to the package cpath (the module could be
-- installed into the default search path then this would not be needed)
package.cpath = package.cpath .. ";" .. os.getenv("HOME") .. "/.local/share/sketchybar_lua/?.so"

-- Require the sketchybar module
sbar = require("sketchybar")

-- Bundle the entire initial configuration into a single message to sketchybar
-- This improves startup times drastically, try removing both the begin and end
-- config calls to see the difference -- yeah..
logger.info("Configuration started")
sbar.begin_config()

require("bar")
require("default")
require("items")
-- No hotload: it restarts the whole config on any file event in this folder,
-- and a burst of them (an editor, git, an agent writing files) makes the bar
-- flicker for as long as it lasts. Reload by hand: sketchybar --reload.
sbar.hotload(false)
sbar.end_config()
logger.info("Synchronous configuration done")

-- Run the event loop of the sketchybar module (without this there will be no
-- callback functions executed in the lua module)
logger.success("Starting event loop...")
sbar.event_loop()
