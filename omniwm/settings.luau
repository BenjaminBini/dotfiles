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
        animationsEnabled = true,
        defaultLayoutType = "dwindle",
        workspaceSwitchWrapAround = true,
        pausePalettePasteDuringSecureInput = true,
        showSecureInputExplanation = false,
        tileSettingsWindow = false,
        slideWorkspaceSwitches = false,
    },
    -- One workspace per monitor.
    workspaces = {
        {
            id = "AD36F001-C57E-41A5-AC1D-DF5249D007F0",
            name = "1",
            layoutType = "dwindle",
            monitorAssignment = { type = "secondary" },
        },
        {
            id = "454CECD4-5E9D-4ED1-95D7-979D48817F5F",
            name = "2",
            layoutType = "dwindle",
            monitorAssignment = { type = "main" },
        },
        {
            id = "BEB842B5-E894-4791-9FD1-397C3CDD3538",
            name = "3",
            layoutType = "dwindle",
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
        { id = "toggleScratchpad.1", binding = "Hyper+J" },
        { id = "assignFocusedWindowToScratchpad.1", binding = "Hyper+Shift+J" },

        -- Defaults.
        { id = "focus.left", binding = "Hyper+Left Arrow" },
        { id = "focus.right", binding = "Hyper+Right Arrow" },
        { id = "focus.up", binding = "Hyper+Up Arrow" },
        { id = "focus.down", binding = "Hyper+Down Arrow" },
        { id = "move.left", binding = "Hyper+Shift+Left Arrow" },
        { id = "move.right", binding = "Hyper+Shift+Right Arrow" },
        { id = "move.up", binding = "Hyper+Shift+Up Arrow" },
        { id = "move.down", binding = "Hyper+Shift+Down Arrow" },
        { id = "moveColumn.left", binding = "Control+Option+Shift+Left Arrow" },
        { id = "moveColumn.right", binding = "Control+Option+Shift+Right Arrow" },
        { id = "moveWindowToWorkspaceUp", binding = "Control+Option+Shift+Up Arrow" },
        { id = "moveWindowToWorkspaceDown", binding = "Control+Option+Shift+Down Arrow" },
        { id = "moveColumnToWorkspaceUp", binding = "Control+Option+Shift+Page Up" },
        { id = "moveColumnToWorkspaceDown", binding = "Control+Option+Shift+Page Down" },
        { id = "focusPrevious", binding = "Hyper+Delete" },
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
        { id = "toggleFullscreen", binding = "Hyper+Return" },
        { id = "toggleFocusedWindowFloating", binding = "Hyper+Shift+Space" },
        { id = "toggleColumnTabbed", binding = "Option+T" },
        { id = "toggleContainerFullPrimarySpan", binding = "Option+Shift+F" },
        { id = "expandContainerToAvailablePrimarySpan", binding = "Control+Option+F" },
        { id = "cycleSizeForward", binding = "Option+Period" },
        { id = "cycleSizeBackward", binding = "Option+Comma" },
        { id = "resetWindowSecondarySpan", binding = "Control+Option+R" },
        { id = "balanceSizes", binding = "Option+Shift+B" },
        { id = "raiseAllFloatingWindows", binding = "Shift+Command+F" },
        { id = "toggleOverview", binding = "Option+Shift+O" },
        {
            binding = "Right Command+F",
            id = "toggleFloatingFocus",
        },
        { id = "toggleQuakeTerminal", binding = {
                keyCode = 10,
                modifiers = 256,
            } },
        { id = "openCommandPalette", binding = "Command+Space" },
        { id = "openMenuAnywhere", binding = "Control+Option+M" },
        { id = "undo", binding = "Option+Command+Z" },
        { id = "redo", binding = "Option+Shift+Command+Z" },
    },
    routing = {
        arrangements = {
            {
                id = "9CAD2A7A-E49F-4E45-A591-D7DCAC681384",
                monitors = {
                    {
                        gridColumn = 0,
                        gridRow = 0,
                        monitorDisplayUUID = "953D2016-AFBD-4B84-9B00-81EAAB4F46FE",
                        monitorName = "P27q-30 (2)",
                    },
                    {
                        gridColumn = 1,
                        gridRow = 0,
                        monitorDisplayUUID = "15395789-BFCE-44B3-AE78-04306964C452",
                        monitorName = "P27q-30 (1)",
                    },
                    {
                        gridColumn = 0,
                        gridRow = 1,
                        monitorDisplayUUID = "37D8832A-2D66-02CA-B9F7-8F30A301B230",
                        monitorName = "Built-in Retina Display",
                    },
                },
            },
        },
        mode = "custom",
    },
    monitors = {
        ranking = {
            {
                displayUUID = "37D8832A-2D66-02CA-B9F7-8F30A301B230",
                name = "Built-in Retina Display",
            },
            {
                displayUUID = "953D2016-AFBD-4B84-9B00-81EAAB4F46FE",
                name = "P27q-30 (2)",
            },
            {
                displayUUID = "15395789-BFCE-44B3-AE78-04306964C452",
                name = "P27q-30 (1)",
            },
        },
    },
    appearance = {
        tabRailMode = "reserved",
        tabRailPosition = "top",
        tabRailAppIcons = false,
    },
    borders = {
        width = 2.5,
        aboveWindows = false,
        gradient = {
            direction = "topLeftToBottomRight",
            enabled = false,
            ["end"] = {
                alpha = 1,
                blue = 0.7,
                green = 1,
                red = 0,
            },
            start = {
                alpha = 1,
                blue = 1,
                green = 0.4,
                red = 0,
            },
        },
        glow = {
            enabled = false,
            opacity = 0.30000000000000004,
            radius = 5,
        },
        inactiveWindowDimming = {
            enabled = false,
            strength = 0.1,
            direction = "dark",
        },
        enabled = true,
    },
    workspaceBar = {
        enabled = true,
        iconOverrides = {
            ["com.anthropic.claudefordesktop"] = "bundle-resource:electron",
        },
        excludedBundleIDs = {
        },
    },
    statusBar = {
        enabled = true,
        showLayout = true,
        showWorkspaceName = true,
        useWorkspaceId = true,
        showAppNames = true,
        pillStyle = false,
        showAllMonitors = true,
        showIcon = true,
        showStateBadges = false,
    },
    niri = {
        fitToVisibleContainerCount = true,
        visibleContainerCount = 2,
        shrinkToFit = true,
        defaultContainerPrimarySpan = "auto",
        edgePeekPercent = 0,
        edgeGaps = false,
        moveWindowStacksIntoColumn = true,
        keepSizeOnUnstack = true,
        containerPrimarySpanPresets = {
            0.3333333333333333,
            0.5,
            0.6666666666666666,
        },
    },
    gaps = {
        size = 15,
        outer = {
            left = 19,
            right = 18,
            top = 18,
            bottom = 19,
        },
        fullscreenUsesOuterGaps = true,
    },
    -- The top gap starts at the physical edge: 32 for the notch, then the same 18
    -- as on the other displays.
    monitorGapOverrides = {
        {
            id = "39ED34C9-7458-4BE8-A288-B140C1EC0DE7",
            monitorDisplayUUID = "37D8832A-2D66-02CA-B9F7-8F30A301B230",
            monitorName = "Built-in Retina Display",
            outerGapTop = 50,
        },
    },
    commandPalette = {
        searchedModes = {
            "windows",
            "applications",
            "commands",
            "files",
            "clipboard",
            "menu",
        },
        unifiedSearch = true,
        openExpanded = true,
    },
    quakeTerminal = {
        position = "bottom",
        widthPercent = 100,
        heightPercent = 35,
        backgroundBlurRadius = 15,
        opacity = 0.75,
        animationDuration = 0,
        autoHide = true,
        backgroundEffect = "glassClear",
        provider = "kitty",
        enabled = true,
        kitty = {
            placement = {
                heightPercent = 50,
                position = "top",
                widthPercent = 100,
            },
            autoHide = true,
            opacity = 0.8500000000000001,
        },
    },
    statusMenu = {
        showControls = true,
        showControlHelp = true,
        showMenuItems = true,
    },
    hiddenBar = {
        hiddenBundleIDs = {
        },
        nativeMenuBundleIDs = {
        },
    },
    focus = {
        parkingEdgeMasksEnabled = false,
        followsWindowToMonitor = true,
        moveCrossesMonitorAtEdge = true,
        crossesMonitorAtEdge = true,
        moveMouseToFocusedWindow = false,
        followsMouse = false,
        edgeNavigationEnabled = true,
    },
    -- Holds the window-list widget.
    island = {
        enabled = true,
    },
    windowSwitcher = {
        enabled = false,
        showFooter = false,
        order = "lastUsed",
    },
    -- A full-width tile splits into two columns, and a column splits into top and
    -- bottom: a tile splits side by side only while its width is at least
    -- height * splitWidthMultiplier. smartSplit would ignore the multiplier.
    dwindle = {
        smartSplit = false,
        splitWidthMultiplier = 1.3,
    },
    scratchpads = {
        autoHide = true,
    },
    mouseWarp = {
        crossingAlignment = "center",
        constrainToArrangement = true,
    },
    gestures = {
        scrollEnabled = false,
        windowMoveEnabled = true,
        windowMoveFingerCount = 3,
        windowResizeEnabled = true,
        windowResizeFingerCount = 4,
        mouseMoveModifier = "off",
    },
    launcher = {
        terminal = "kitty",
        entries = {
            {
                arguments = {},
                command = "",
                id = "98B88DE9-CDD5-4FE6-A0A2-2A0C88C785C0",
                interpreter = "",
                keywords = "",
                kind = "application",
                name = "Firefox Nightly",
                path = "/Applications/Firefox Nightly.app",
                shell = "defaultShell",
                shellExecutable = "",
                terminal = "defaultTerminal",
                workingDirectory = "",
            },
        },
        appFolders = {
        },
    },
}

return settings
