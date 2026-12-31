--!strict
-- Hyper+Space switches the Dwindle workspace you're on between two arrangements:
--   one full-size tile, every window a tab
--   two columns with tabs
-- From any other arrangement, the first press goes to one tile.

type Side = { members: { string }, shown: string? }

-- The windows last seen in the right column, by window ID.
local wasRight: { [string]: boolean } = {}

local function tile(side: Side, focused: string?): ConfigDwindleNode
    local active = table.find(side.members, focused or "") or table.find(side.members, side.shown or "") or 1
    return { kind = "leaf", members = side.members, active = active }
end

local function add(side: Side, members: { read [number]: string }, active: number)
    for index, id in members do
        table.insert(side.members, id)
        if index == active then side.shown = id end
    end
end

local function hasColumns(tree: ConfigDwindleTree): boolean
    local root = tree.nodes[1]
    return root.kind == "split" and root.orientation == "horizontal"
end

-- The windows left and right of the first split. Nodes come in preorder: the
-- left side ends once its subtree is complete, and the rest is on the right.
local function columns(tree: ConfigDwindleTree): (Side, Side)
    local left: Side, right: Side = { members = {} }, { members = {} }
    local side, pending = left, 1
    for index, node in tree.nodes do
        if index == 1 then continue end
        if node.kind == "split" then
            pending += 1
        else
            add(side, node.members, node.active)
            pending -= 1
            if pending == 0 then side = right end
        end
    end
    return left, right
end

local function allWindows(tree: ConfigDwindleTree): Side
    local all: Side = { members = {} }
    for _, node in tree.nodes do
        if node.kind == "leaf" then add(all, node.members, node.active) end
    end
    return all
end

local function replace(tree: ConfigDwindleTree, nodes: { ConfigDwindleNode })
    omniwm.dispatch("dwindle", "replace", { workspaceId = tree.workspaceId, revision = tree.revision, nodes = nodes })
end

local function showOneTile(tree: ConfigDwindleTree, focused: string?)
    if hasColumns(tree) then
        local left, right = columns(tree)
        for _, id in left.members do wasRight[id] = nil end
        for _, id in right.members do wasRight[id] = true end
    end
    replace(tree, { tile(allWindows(tree), focused) })
end

-- Without two columns to start from, windows return to the column they were
-- last in. If that leaves one empty, the focused window goes right alone.
local function showTwoColumns(tree: ConfigDwindleTree, focused: string?)
    local left: Side, right: Side = { members = {} }, { members = {} }
    if hasColumns(tree) then
        left, right = columns(tree)
    else
        local all = allWindows(tree).members
        if #all < 2 then return end
        for _, id in all do table.insert(if wasRight[id] then right.members else left.members, id) end
        if #left.members == 0 or #right.members == 0 then
            left, right = { members = {} }, { members = {} }
            for _, id in all do table.insert(if id == focused then right.members else left.members, id) end
            if #right.members == 0 then return end
        end
    end
    replace(tree, {
        { kind = "split", orientation = "horizontal", ratio = 1 },
        tile(left, focused),
        tile(right, focused),
    })
end

local function isFullscreen(ctx: ConfigContext): boolean
    for _, window in assert(ctx.workspaceWindows) do
        if window.id == ctx.windowId then return window.fullscreen == "omniwm" end
    end
    return false
end

omniwm.keymap.set("Hyper+Space", function(ctx: ConfigContext)
    local tree = ctx.dwindle
    if not tree or #tree.nodes == 0 then return end
    -- OmniWM refuses to rearrange a workspace with a fullscreen window. It already
    -- looks like one tile, so leave fullscreen and show the columns.
    local wasFullscreen = isFullscreen(ctx)
    if wasFullscreen then omniwm.dispatch(omniwm.cmd.toggleFullscreen()) end
    if #tree.nodes == 1 then
        showTwoColumns(tree, ctx.windowId)
    elseif not wasFullscreen then
        showOneTile(tree, ctx.windowId)
    end
end, { label = "Toggle one tile / two columns", reads = { "dwindle", "workspaceWindows" } })

-- OmniWM can't read the cursor position, so ask macOS for the ID of the display
-- under it. A display includes the top edge of its frame, not the bottom one.
local CURSOR_DISPLAY_ID = [[
ObjC.import("AppKit")
const cursor = $.NSEvent.mouseLocation
const screen = ObjC.unwrap($.NSScreen.screens).find(({ frame: { origin, size } }) =>
    cursor.x >= origin.x && cursor.x < origin.x + size.width &&
    cursor.y > origin.y && cursor.y <= origin.y + size.height)
screen.deviceDescription.objectForKey("NSScreenNumber").js
]]

local function withCursorDisplay(callback: (display: string) -> ())
    omniwm.launch({ "/usr/bin/osascript", "-l", "JavaScript", "-e", CURSOR_DISPLAY_ID }, function(result)
        assert(result.code == 0, result.stderr)
        local display = string.gsub(result.stdout, "%s+$", "")
        callback(display)
    end)
end

omniwm.keymap.set("Hyper+Shift+Return", function(ctx: ConfigContext)
    local window = ctx.windowId
    if not window then return end
    withCursorDisplay(function(display)
        omniwm.dispatch("window", "move-to-workspace", window, { display = display })
    end)
end, { label = "Move window to the display with the cursor" })

-- Hyper+letter brings an app forward, launching it if needed. If the app is
-- already active, it goes to its next window. While Hyper is held, the
-- window-list widget shows the app's windows on the display with the cursor.
-- OmniWM names keys by their position on a US keyboard: the comments give the
-- letter on AZERTY where it differs.
local APPS = {
    Q = "com.apple.ActivityMonitor", -- A
    C = "com.anthropic.claudefordesktop",
    E = "com.microsoft.Excel",
    F = "org.mozilla.nightly",
    G = "com.DanPristupov.Fork",
    L = "com.tinyspeck.slackmacgap",
    Semicolon = "com.tinyspeck.slackmacgap", -- M
    O = "com.microsoft.Outlook",
    P = "com.electron.wispr-flow",
    A = "com.jinghaoshe.qspace.pro", -- Q
    S = "com.spotify.client",
    T = "com.googlecode.iterm2",
    V = "com.microsoft.VSCode",
    Z = "com.microsoft.Word", -- W
    X = "com.openai.codex",
    W = "com.apple.systempreferences", -- Z
}

-- Caps Lock acts as Hyper by sending F18 (key code 79). OmniWM scripts can't see
-- it being released, so this script ends when it is.
-- Caps Lock is remapped to F18 (79), or to Right Control (62) on the keyboards where
-- Tinycast's secure input compatibility applies.
local WAIT_FOR_HYPER_RELEASE = [=[
ObjC.import("CoreGraphics")
ObjC.bindFunction("CGEventSourceKeyState", ["bool", ["int", "unsigned short"]])
const isDown = key => $.CGEventSourceKeyState(1, key)
while (isDown(79) || isDown(62)) delay(0.02)
]=]
local MAX_TITLE_LENGTH = 60

-- From the first shortcut until Hyper is released.
local isHyperHeld = false
local listDisplay: string? = nil
local list: string? = nil

-- In the order they were opened, so the list doesn't move between presses.
local function windowsOf(bundleId: string, windows: { read [number]: ConfigWindowRow }): { ConfigWindowRow }
    local found = {}
    for _, window in windows do
        if window.bundleId == bundleId and not window.minimized and window.hiddenReason ~= "scratchpad" then
            table.insert(found, window)
        end
    end
    table.sort(found, function(a, b) return (a.windowNumber or 0) < (b.windowNumber or 0) end)
    return found
end

local function lastUsed(windows: { ConfigWindowRow }): number
    local position, best = 1, math.huge
    for index, window in windows do
        local rank = window.focusRank or math.huge
        if rank < best then position, best = index, rank end
    end
    return position
end

-- Userchrome Toggle Extended marks Firefox titles with U+180E, which is drawn as a dotted box.
local function listTitle(window: ConfigWindowRow): string
    local title = string.gsub(string.gsub(window.title or "", "\u{180E}", ""), "%c", " ")
    if title == "" then return "Untitled" end
    local cut = utf8.offset(title, MAX_TITLE_LENGTH + 1)
    return if cut then string.sub(title, 1, cut - 1) else title
end

local function listText(bundleId: string, windows: { ConfigWindowRow }, current: number): string
    local lines = { bundleId, tostring(current) }
    for _, window in windows do table.insert(lines, listTitle(window)) end
    return table.concat(lines, "\n")
end

-- An empty value hides the list.
local function updateWidget()
    local value = if listDisplay and list then listDisplay .. "\n" .. list else ""
    omniwm.dispatch("shell", "set", "windowList", value)
end

local function setList(newList: string?)
    list = newList
    if isHyperHeld then
        updateWidget()
        return
    end
    isHyperHeld = true
    withCursorDisplay(function(display)
        listDisplay = display
        updateWidget()
        omniwm.launch({ "/usr/bin/osascript", "-l", "JavaScript", "-e", WAIT_FOR_HYPER_RELEASE }, function(result)
            isHyperHeld, listDisplay, list = false, nil, nil
            updateWidget()
            assert(result.code == 0, result.stderr)
        end)
    end)
end

for key, bundleId in APPS do
    omniwm.keymap.set("Hyper+" .. key, function(ctx: ConfigContext)
        local windows = windowsOf(bundleId, assert(ctx.windows))
        local current: number
        if ctx.bundleId ~= bundleId then
            omniwm.openApp(bundleId)
            current = lastUsed(windows)
        else
            local focused = 0
            for index, window in windows do
                if window.id == ctx.windowId then focused = index end
            end
            current = focused % math.max(#windows, 1) + 1
            if #windows > 1 then omniwm.dispatch("window", "navigate", windows[current].id) end
        end
        setList(if #windows > 1 then listText(bundleId, windows, current) else nil)
    end, { label = "Open " .. bundleId, reads = { "windows", "details" } })
end

-- OmniWM leaves Firefox's picture-in-picture window alone, but not Firefox Nightly's.
-- So it floats, and follows its display from workspace to workspace.
local PIP_APP, PIP_TITLE = "org.mozilla.nightly", "Picture-in-Picture"

omniwm.rule{ bundleId = PIP_APP, titleRegex = "^" .. PIP_TITLE .. "$", layout = "float" }

omniwm.on("workspace.active", function(event: ConfigWorkspaceEvent)
    local isShown: { [string]: boolean? } = {}
    for _, workspace in assert(event.workspaces) do isShown[workspace.name] = workspace.visible end
    for _, window in assert(event.windows) do
        if window.bundleId == PIP_APP and window.title == PIP_TITLE and not isShown[window.workspace] then
            omniwm.dispatch("window", "move-to-workspace", window.id, { display = assert(window.monitor) })
        end
    end
end, { reads = { "windows", "workspaces", "details" } })
