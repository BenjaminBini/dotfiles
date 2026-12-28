--!strict
-- OmniWM runs on its defaults; this file holds only what differs from them.
-- OmniWM's Settings window writes here too.
-- Reference: https://omniwm.app/config/settings-reference/
local settings: OmniWMSettings = {
    general = {
        -- Caps Lock held is Hyper. Shift stays out of it, so Hyper+Shift is
        -- a second set of shortcuts.
        systemHyperTrigger = "Caps Lock",
        hyperKeyModifiers = "Control+Option+Command",
    },
    -- The default workspaces, except that 8 and 9 live on the third monitor,
    -- which has none by default.
    workspaces = {
        {
            id = "AD36F001-C57E-41A5-AC1D-DF5249D007F0",
            name = "1",
            layoutType = "default",
            monitorAssignment = { type = "main" },
        },
        {
            id = "454CECD4-5E9D-4ED1-95D7-979D48817F5F",
            name = "2",
            layoutType = "default",
            monitorAssignment = { type = "main" },
        },
        {
            id = "BEB842B5-E894-4791-9FD1-397C3CDD3538",
            name = "3",
            layoutType = "default",
            monitorAssignment = { type = "main" },
        },
        {
            id = "248AA883-2261-4D45-943C-79C0E46A232B",
            name = "4",
            layoutType = "default",
            monitorAssignment = { type = "main" },
        },
        {
            id = "8B8C45D6-CE9E-41D9-BD50-BE4989D5E3DE",
            name = "5",
            layoutType = "default",
            monitorAssignment = { type = "main" },
        },
        {
            id = "5953F2BF-A378-4266-91B2-287174C4FA4D",
            name = "6",
            layoutType = "default",
            monitorAssignment = { type = "secondary" },
        },
        {
            id = "A7D5E104-6985-4516-8ED5-07F144F2A33D",
            name = "7",
            layoutType = "default",
            monitorAssignment = { type = "secondary" },
        },
        {
            id = "0E18F6B0-345A-4078-8B21-33641F07A861",
            name = "8",
            layoutType = "default",
            monitorAssignment = { type = "tertiary" },
        },
        {
            id = "8D4D711C-2B2F-4FEC-86BF-FA952037738A",
            name = "9",
            layoutType = "default",
            monitorAssignment = { type = "tertiary" },
        },
    },
    -- OmniWM unassigns every action missing from this list, so it repeats the
    -- defaults. Keys are named by their position on a US keyboard.
    hotkeys = {
        -- On these keys the default Option shortcuts would take { } [ ] | away
        -- from the AZERTY layout, so Hyper replaces Option.
        { id = "switchWorkspace.0", binding = "Hyper+1" },
        { id = "switchWorkspace.1", binding = "Hyper+2" },
        { id = "switchWorkspace.2", binding = "Hyper+3" },
        { id = "switchWorkspace.3", binding = "Hyper+4" },
        { id = "switchWorkspace.4", binding = "Hyper+5" },
        { id = "switchWorkspace.5", binding = "Hyper+6" },
        { id = "switchWorkspace.6", binding = "Hyper+7" },
        { id = "switchWorkspace.7", binding = "Hyper+8" },
        { id = "switchWorkspace.8", binding = "Hyper+9" },
        { id = "moveToWorkspace.0", binding = "Hyper+Shift+1" },
        { id = "moveToWorkspace.1", binding = "Hyper+Shift+2" },
        { id = "moveToWorkspace.2", binding = "Hyper+Shift+3" },
        { id = "moveToWorkspace.3", binding = "Hyper+Shift+4" },
        { id = "moveToWorkspace.4", binding = "Hyper+Shift+5" },
        { id = "moveToWorkspace.5", binding = "Hyper+Shift+6" },
        { id = "moveToWorkspace.6", binding = "Hyper+Shift+7" },
        { id = "moveToWorkspace.7", binding = "Hyper+Shift+8" },
        { id = "moveToWorkspace.8", binding = "Hyper+Shift+9" },
        { id = "resizeContainerPrimarySpan.shrink", binding = "Hyper+Minus" },
        { id = "resizeContainerPrimarySpan.grow", binding = "Hyper+Equal" },
        { id = "resizeWindowSecondarySpan.shrink", binding = "Hyper+Shift+Minus" },
        { id = "resizeWindowSecondarySpan.grow", binding = "Hyper+Shift+Equal" },
        { id = "toggleWorkspaceLayout", binding = "Hyper+Shift+L" },

        -- Defaults.
        { id = "focus.left", binding = "Option+Left Arrow" },
        { id = "focus.right", binding = "Option+Right Arrow" },
        { id = "focus.up", binding = "Option+Up Arrow" },
        { id = "focus.down", binding = "Option+Down Arrow" },
        { id = "move.left", binding = "Option+Shift+Left Arrow" },
        { id = "move.right", binding = "Option+Shift+Right Arrow" },
        { id = "move.up", binding = "Option+Shift+Up Arrow" },
        { id = "move.down", binding = "Option+Shift+Down Arrow" },
        { id = "moveColumn.left", binding = "Control+Option+Shift+Left Arrow" },
        { id = "moveColumn.right", binding = "Control+Option+Shift+Right Arrow" },
        { id = "moveWindowToWorkspaceUp", binding = "Control+Option+Shift+Up Arrow" },
        { id = "moveWindowToWorkspaceDown", binding = "Control+Option+Shift+Down Arrow" },
        { id = "moveColumnToWorkspaceUp", binding = "Control+Option+Shift+Page Up" },
        { id = "moveColumnToWorkspaceDown", binding = "Control+Option+Shift+Page Down" },
        { id = "focusPrevious", binding = "Option+Tab" },
        { id = "workspaceBackAndForth", binding = "Control+Option+Tab" },
        { id = "focusMonitorNext", binding = "Control+Command+Tab" },
        { id = "focusMonitorLast", binding = "Control+Command+Grave" },
        { id = "focusColumnFirst", binding = "Option+Home" },
        { id = "focusColumnLast", binding = "Option+End" },
        { id = "moveColumnToFirst", binding = "Control+Option+Home" },
        { id = "moveColumnToLast", binding = "Control+Option+End" },
        { id = "focusColumn.0", binding = "Control+Option+1" },
        { id = "focusColumn.1", binding = "Control+Option+2" },
        { id = "focusColumn.2", binding = "Control+Option+3" },
        { id = "focusColumn.3", binding = "Control+Option+4" },
        { id = "focusColumn.4", binding = "Control+Option+5" },
        { id = "focusColumn.5", binding = "Control+Option+6" },
        { id = "focusColumn.6", binding = "Control+Option+7" },
        { id = "focusColumn.7", binding = "Control+Option+8" },
        { id = "focusColumn.8", binding = "Control+Option+9" },
        { id = "toggleFullscreen", binding = "Option+Return" },
        { id = "toggleColumnTabbed", binding = "Option+T" },
        { id = "toggleContainerFullPrimarySpan", binding = "Option+Shift+F" },
        { id = "expandContainerToAvailablePrimarySpan", binding = "Control+Option+F" },
        { id = "cycleSizeForward", binding = "Option+Period" },
        { id = "cycleSizeBackward", binding = "Option+Comma" },
        { id = "resetWindowSecondarySpan", binding = "Control+Option+R" },
        { id = "balanceSizes", binding = "Option+Shift+B" },
        { id = "raiseAllFloatingWindows", binding = "Option+Shift+R" },
        { id = "toggleOverview", binding = "Option+Shift+O" },
        { id = "toggleQuakeTerminal", binding = "Option+Grave" },
        { id = "openCommandPalette", binding = "Control+Option+Space" },
        { id = "openMenuAnywhere", binding = "Control+Option+M" },
        { id = "undo", binding = "Option+Command+Z" },
        { id = "redo", binding = "Option+Shift+Command+Z" },
    },
}

return settings
