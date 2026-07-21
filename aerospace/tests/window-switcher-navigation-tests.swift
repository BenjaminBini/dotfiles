import Foundation

private enum TestFailure: Error, CustomStringConvertible {
    case expected(String)

    var description: String {
        switch self {
        case let .expected(message): message
        }
    }
}

private func expect<T: Equatable>(_ actual: T, equals expected: T, _ message: String) throws {
    guard actual == expected else {
        throw TestFailure.expected("\(message): expected \(expected), got \(actual)")
    }
}

private func window(
    id: Int,
    appID: String,
    appName: String,
    title: String,
    lastFocusOrder: Int
) -> SwitcherWindow {
    SwitcherWindow(
        id: id,
        title: title,
        appBundleID: appID,
        appName: appName,
        lastFocusOrder: lastFocusOrder
    )
}

private func pressingDownSelectsNextDisplayedWindow() throws {
    let snapshot = AltTabSnapshot(windows: [
        window(id: 11, appID: "com.example.editor", appName: "Editor", title: "One", lastFocusOrder: 0),
        window(id: 21, appID: "com.example.browser", appName: "Browser", title: "Web", lastFocusOrder: 1),
        window(id: 12, appID: "com.example.editor", appName: "Editor", title: "Two", lastFocusOrder: 2),
    ])

    let state = try WindowSwitcherNavigation.navigate(
        .down,
        snapshot: snapshot,
        previousState: nil,
        now: 100
    )

    try expect(state.focusedWindowID, equals: 12, "down should select the next displayed row")
    try expect(state.apps[0].windows.map(\.id), equals: [11, 12], "panel order should match navigation order")
}

private func currentStateProvidesPreFocusRollbackSelection() throws {
    let snapshot = AltTabSnapshot(windows: [
        window(id: 11, appID: "com.example.editor", appName: "Editor", title: "One", lastFocusOrder: 0),
        window(id: 12, appID: "com.example.editor", appName: "Editor", title: "Two", lastFocusOrder: 1),
    ])

    let state = try WindowSwitcherNavigation.currentState(snapshot: snapshot, now: 100)

    try expect(state.focusedWindowID, equals: 11, "rollback should select the pre-focus AltTab window")
    try expect(state.apps[0].windows.map(\.id), equals: [11, 12], "rollback should preserve the pre-focus MRU rows")
}

private func pressingUpFromFirstWindowWrapsToLastDisplayedWindow() throws {
    let snapshot = AltTabSnapshot(windows: [
        window(id: 11, appID: "com.example.editor", appName: "Editor", title: "One", lastFocusOrder: 0),
        window(id: 12, appID: "com.example.editor", appName: "Editor", title: "Two", lastFocusOrder: 1),
    ])

    let state = try WindowSwitcherNavigation.navigate(
        .up,
        snapshot: snapshot,
        previousState: nil,
        now: 100
    )

    try expect(state.focusedWindowID, equals: 12, "up from the first row should wrap to the last row")
}

private func pressingRightSelectsNextAppTabAndItsFirstWindow() throws {
    let snapshot = AltTabSnapshot(windows: [
        window(id: 11, appID: "com.example.editor", appName: "Editor", title: "One", lastFocusOrder: 0),
        window(id: 21, appID: "com.example.browser", appName: "Browser", title: "Web", lastFocusOrder: 1),
        window(id: 22, appID: "com.example.browser", appName: "Browser", title: "Docs", lastFocusOrder: 2),
    ])

    let state = try WindowSwitcherNavigation.navigate(
        .right,
        snapshot: snapshot,
        previousState: nil,
        now: 100
    )

    try expect(state.selectedAppID, equals: "com.example.browser", "right should select the next app tab")
    try expect(state.focusedWindowID, equals: 21, "tab changes should select that app's first MRU window")
}

private func systemSettingsUsesShortTabLabel() throws {
    let snapshot = AltTabSnapshot(windows: [
        window(
            id: 41,
            appID: "com.apple.systempreferences",
            appName: "System Settings",
            title: "Displays",
            lastFocusOrder: 0
        ),
    ])

    let state = try WindowSwitcherNavigation.navigate(
        .down,
        snapshot: snapshot,
        previousState: nil,
        now: 100
    )

    try expect(state.apps[0].name, equals: "Settings", "System Settings should use the short tab label")
}

private func returningToTabSelectsItsLatestAltTabFocusedWindow() throws {
    let previousState = SwitcherState(
        focusedWindowID: 21,
        selectedAppID: "com.example.browser",
        updatedAt: 99.5,
        apps: [
            SwitcherApp(
                id: "com.example.editor",
                name: "Editor",
                windows: [
                    window(id: 11, appID: "com.example.editor", appName: "Editor", title: "One", lastFocusOrder: 0),
                    window(id: 12, appID: "com.example.editor", appName: "Editor", title: "Two", lastFocusOrder: 1),
                ]
            ),
            SwitcherApp(
                id: "com.example.browser",
                name: "Browser",
                windows: [
                    window(id: 21, appID: "com.example.browser", appName: "Browser", title: "Web", lastFocusOrder: 2),
                ]
            ),
        ]
    )
    let refreshedSnapshot = AltTabSnapshot(windows: [
        window(id: 21, appID: "com.example.browser", appName: "Browser", title: "Web", lastFocusOrder: 0),
        window(id: 12, appID: "com.example.editor", appName: "Editor", title: "Two", lastFocusOrder: 1),
        window(id: 11, appID: "com.example.editor", appName: "Editor", title: "One", lastFocusOrder: 2),
    ])

    let state = try WindowSwitcherNavigation.navigate(
        .left,
        snapshot: refreshedSnapshot,
        previousState: previousState,
        now: 100
    )

    try expect(state.apps[0].windows.map(\.id), equals: [11, 12], "returning to a tab should preserve its displayed order")
    try expect(state.focusedWindowID, equals: 12, "returning to a tab should use AltTab's latest focused window")
}

private func visibleSessionKeepsItsDisplayedWindowOrder() throws {
    let previousState = SwitcherState(
        focusedWindowID: 12,
        selectedAppID: "com.example.editor",
        updatedAt: 99.5,
        apps: [
            SwitcherApp(
                id: "com.example.editor",
                name: "Editor",
                windows: [
                    window(id: 11, appID: "com.example.editor", appName: "Editor", title: "One", lastFocusOrder: 0),
                    window(id: 12, appID: "com.example.editor", appName: "Editor", title: "Two", lastFocusOrder: 1),
                    window(id: 13, appID: "com.example.editor", appName: "Editor", title: "Three", lastFocusOrder: 2),
                ]
            ),
        ]
    )
    let refreshedSnapshot = AltTabSnapshot(windows: [
        window(id: 12, appID: "com.example.editor", appName: "Editor", title: "Two", lastFocusOrder: 0),
        window(id: 11, appID: "com.example.editor", appName: "Editor", title: "One", lastFocusOrder: 1),
        window(id: 13, appID: "com.example.editor", appName: "Editor", title: "Three", lastFocusOrder: 2),
    ])

    let state = try WindowSwitcherNavigation.navigate(
        .down,
        snapshot: refreshedSnapshot,
        previousState: previousState,
        now: 100
    )

    try expect(state.apps[0].windows.map(\.id), equals: [11, 12, 13], "visible rows should not reorder with MRU")
    try expect(state.focusedWindowID, equals: 13, "down should follow the frozen displayed order")
}

private func visibleSessionReconcilesClosedAndNewEntriesWithoutReorderingSurvivors() throws {
    let previousState = SwitcherState(
        focusedWindowID: 11,
        selectedAppID: "com.example.editor",
        updatedAt: 99.5,
        apps: [
            SwitcherApp(
                id: "com.example.editor",
                name: "Editor",
                windows: [
                    window(id: 11, appID: "com.example.editor", appName: "Editor", title: "One", lastFocusOrder: 0),
                    window(id: 12, appID: "com.example.editor", appName: "Editor", title: "Closed", lastFocusOrder: 1),
                ]
            ),
            SwitcherApp(
                id: "com.example.browser",
                name: "Browser",
                windows: [
                    window(id: 21, appID: "com.example.browser", appName: "Browser", title: "Web", lastFocusOrder: 2),
                ]
            ),
        ]
    )
    let refreshedSnapshot = AltTabSnapshot(windows: [
        window(id: 11, appID: "com.example.editor", appName: "Editor", title: "One", lastFocusOrder: 0),
        window(id: 31, appID: "com.example.chat", appName: "Chat", title: "Team", lastFocusOrder: 1),
        window(id: 13, appID: "com.example.editor", appName: "Editor", title: "New", lastFocusOrder: 2),
        window(id: 21, appID: "com.example.browser", appName: "Browser", title: "Web", lastFocusOrder: 3),
    ])

    let state = try WindowSwitcherNavigation.navigate(
        .down,
        snapshot: refreshedSnapshot,
        previousState: previousState,
        now: 100
    )

    try expect(state.apps.map(\.id), equals: ["com.example.editor", "com.example.browser", "com.example.chat"], "surviving tabs should stay ordered and new tabs should append")
    try expect(state.apps[0].windows.map(\.id), equals: [11, 13], "closed rows should disappear and new rows should append")
    try expect(state.focusedWindowID, equals: 13, "navigation should use the reconciled rows")
}

private func externalFocusChangeStartsFreshBarOrderSession() throws {
    let previousState = SwitcherState(
        focusedWindowID: 11,
        selectedAppID: "com.example.editor",
        updatedAt: 99.5,
        apps: [
            SwitcherApp(
                id: "com.example.editor",
                name: "Editor",
                windows: [
                    window(id: 11, appID: "com.example.editor", appName: "Editor", title: "One", lastFocusOrder: 0),
                ]
            ),
        ]
    )
    let refreshedSnapshot = AltTabSnapshot(windows: [
        window(id: 21, appID: "com.example.browser", appName: "Browser", title: "Web", lastFocusOrder: 0),
        window(id: 11, appID: "com.example.editor", appName: "Editor", title: "One", lastFocusOrder: 1),
        window(id: 22, appID: "com.example.browser", appName: "Browser", title: "Docs", lastFocusOrder: 2),
    ])

    let state = try WindowSwitcherNavigation.navigate(
        .down,
        snapshot: refreshedSnapshot,
        previousState: previousState,
        now: 100
    )

    try expect(state.selectedAppID, equals: "com.example.browser", "external focus should replace the selected tab")
    try expect(state.apps.map(\.id), equals: ["com.example.editor", "com.example.browser"], "external focus should rebuild tab order by lowest window id")
    try expect(state.focusedWindowID, equals: 22, "navigation should continue from the externally focused row")
}

private func pressingLeftFromFirstTabWrapsToLastTab() throws {
    let snapshot = AltTabSnapshot(windows: [
        window(id: 11, appID: "com.example.editor", appName: "Editor", title: "One", lastFocusOrder: 0),
        window(id: 21, appID: "com.example.browser", appName: "Browser", title: "Web", lastFocusOrder: 1),
        window(id: 31, appID: "com.example.chat", appName: "Chat", title: "Team", lastFocusOrder: 2),
    ])

    let state = try WindowSwitcherNavigation.navigate(
        .left,
        snapshot: snapshot,
        previousState: nil,
        now: 100
    )

    try expect(state.selectedAppID, equals: "com.example.chat", "left from the first tab should wrap to the last tab")
    try expect(state.focusedWindowID, equals: 31, "wrapped tab should select its first window")
}

private func expiredPanelStartsFreshMRUSession() throws {
    let previousState = SwitcherState(
        focusedWindowID: 12,
        selectedAppID: "com.example.editor",
        updatedAt: 98,
        apps: [
            SwitcherApp(
                id: "com.example.editor",
                name: "Editor",
                windows: [
                    window(id: 11, appID: "com.example.editor", appName: "Editor", title: "One", lastFocusOrder: 0),
                    window(id: 12, appID: "com.example.editor", appName: "Editor", title: "Two", lastFocusOrder: 1),
                    window(id: 13, appID: "com.example.editor", appName: "Editor", title: "Three", lastFocusOrder: 2),
                ]
            ),
        ]
    )
    let refreshedSnapshot = AltTabSnapshot(windows: [
        window(id: 12, appID: "com.example.editor", appName: "Editor", title: "Two", lastFocusOrder: 0),
        window(id: 11, appID: "com.example.editor", appName: "Editor", title: "One", lastFocusOrder: 1),
        window(id: 13, appID: "com.example.editor", appName: "Editor", title: "Three", lastFocusOrder: 2),
    ])

    let state = try WindowSwitcherNavigation.navigate(
        .down,
        snapshot: refreshedSnapshot,
        previousState: previousState,
        now: 100
    )

    try expect(state.apps[0].windows.map(\.id), equals: [12, 11, 13], "expired sessions should rebuild displayed MRU order")
    try expect(state.focusedWindowID, equals: 11, "navigation should start from the fresh MRU selection")
}

@main
private struct WindowSwitcherNavigationTests {
    static func main() throws {
        try pressingDownSelectsNextDisplayedWindow()
        print("PASS pressingDownSelectsNextDisplayedWindow")
        try currentStateProvidesPreFocusRollbackSelection()
        print("PASS currentStateProvidesPreFocusRollbackSelection")
        try pressingUpFromFirstWindowWrapsToLastDisplayedWindow()
        print("PASS pressingUpFromFirstWindowWrapsToLastDisplayedWindow")
        try pressingRightSelectsNextAppTabAndItsFirstWindow()
        print("PASS pressingRightSelectsNextAppTabAndItsFirstWindow")
        try systemSettingsUsesShortTabLabel()
        print("PASS systemSettingsUsesShortTabLabel")
        try returningToTabSelectsItsLatestAltTabFocusedWindow()
        print("PASS returningToTabSelectsItsLatestAltTabFocusedWindow")
        try visibleSessionKeepsItsDisplayedWindowOrder()
        print("PASS visibleSessionKeepsItsDisplayedWindowOrder")
        try visibleSessionReconcilesClosedAndNewEntriesWithoutReorderingSurvivors()
        print("PASS visibleSessionReconcilesClosedAndNewEntriesWithoutReorderingSurvivors")
        try externalFocusChangeStartsFreshBarOrderSession()
        print("PASS externalFocusChangeStartsFreshBarOrderSession")
        try pressingLeftFromFirstTabWrapsToLastTab()
        print("PASS pressingLeftFromFirstTabWrapsToLastTab")
        try expiredPanelStartsFreshMRUSession()
        print("PASS expiredPanelStartsFreshMRUSession")
    }
}
