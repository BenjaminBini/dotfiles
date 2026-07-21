import Foundation

struct AltTabSnapshot: Codable, Equatable {
    let windows: [SwitcherWindow]
}

struct SwitcherWindow: Codable, Equatable {
    let id: Int
    let title: String
    let appBundleID: String
    let appName: String
    let lastFocusOrder: Int

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case appBundleID = "appBundleId"
        case appName
        case lastFocusOrder
    }

    var appID: String {
        appBundleID.isEmpty ? "name:\(appName)" : appBundleID
    }

    var tabName: String {
        appBundleID == "com.apple.systempreferences" ? "Settings" : appName
    }
}

struct SwitcherApp: Codable, Equatable {
    let id: String
    let name: String
    var windows: [SwitcherWindow]
}

struct SwitcherState: Codable, Equatable {
    var focusedWindowID: Int
    var selectedAppID: String
    var updatedAt: TimeInterval
    var apps: [SwitcherApp]
}

enum NavigationDirection: String {
    case up
    case down
    case left
    case right
}

enum WindowSwitcherNavigationError: Error {
    case noWindows
}

enum WindowSwitcherNavigation {
    static let sessionTimeout: TimeInterval = 1.35

    private static func orderedWindows(from snapshot: AltTabSnapshot) -> [SwitcherWindow] {
        snapshot.windows.sorted {
            if $0.lastFocusOrder == $1.lastFocusOrder {
                return $0.id < $1.id
            }
            return $0.lastFocusOrder < $1.lastFocusOrder
        }
    }

    private static func apps(from orderedWindows: [SwitcherWindow]) -> [SwitcherApp] {
        var apps: [SwitcherApp] = []
        for window in orderedWindows {
            if let index = apps.firstIndex(where: { $0.id == window.appID }) {
                apps[index].windows.append(window)
            } else {
                apps.append(SwitcherApp(id: window.appID, name: window.tabName, windows: [window]))
            }
        }
        // Bar order matches SketchyBar's window strip: apps ordered by their lowest window id.
        return apps.sorted { $0.windows.map(\.id).min()! < $1.windows.map(\.id).min()! }
    }

    private static func reconcile(
        previousApps: [SwitcherApp],
        snapshotApps: [SwitcherApp]
    ) -> [SwitcherApp] {
        let freshWindowsByID = Dictionary(
            uniqueKeysWithValues: snapshotApps.flatMap(\.windows).map { ($0.id, $0) }
        )
        var reconciledApps: [SwitcherApp] = []

        for previousApp in previousApps {
            guard let freshApp = snapshotApps.first(where: { $0.id == previousApp.id }) else {
                continue
            }
            var windows = previousApp.windows.compactMap { previousWindow -> SwitcherWindow? in
                guard let freshWindow = freshWindowsByID[previousWindow.id], freshWindow.appID == previousApp.id else {
                    return nil
                }
                return freshWindow
            }
            let survivingIDs = Set(windows.map(\.id))
            windows.append(contentsOf: freshApp.windows.filter { !survivingIDs.contains($0.id) })
            if !windows.isEmpty {
                reconciledApps.append(SwitcherApp(id: freshApp.id, name: freshApp.name, windows: windows))
            }
        }

        let survivingAppIDs = Set(reconciledApps.map(\.id))
        reconciledApps.append(contentsOf: snapshotApps.filter { !survivingAppIDs.contains($0.id) })
        return reconciledApps
    }

    static func currentState(
        snapshot: AltTabSnapshot,
        now: TimeInterval
    ) throws -> SwitcherState {
        let windows = orderedWindows(from: snapshot)
        guard let focusedWindow = windows.first else {
            throw WindowSwitcherNavigationError.noWindows
        }
        return SwitcherState(
            focusedWindowID: focusedWindow.id,
            selectedAppID: focusedWindow.appID,
            updatedAt: now,
            apps: apps(from: windows)
        )
    }

    static func navigate(
        _ direction: NavigationDirection,
        snapshot: AltTabSnapshot,
        previousState: SwitcherState?,
        now: TimeInterval
    ) throws -> SwitcherState {
        let freshState = try currentState(snapshot: snapshot, now: now)

        let elapsed = previousState.map { now - $0.updatedAt }
        let sessionIsActive = elapsed.map { $0 >= 0 && $0 <= sessionTimeout } ?? false
        let externalFocusIsUnchanged = previousState?.focusedWindowID == freshState.focusedWindowID
        var state: SwitcherState
        if let previousState, sessionIsActive, externalFocusIsUnchanged {
            state = previousState
            state.updatedAt = now
            state.apps = reconcile(previousApps: previousState.apps, snapshotApps: freshState.apps)
        } else {
            state = freshState
        }
        switch direction {
        case .up, .down:
            guard
                let app = state.apps.first(where: { $0.id == state.selectedAppID }),
                let index = app.windows.firstIndex(where: { $0.id == state.focusedWindowID })
            else {
                return state
            }
            let offset = direction == .down ? 1 : app.windows.count - 1
            state.focusedWindowID = app.windows[(index + offset) % app.windows.count].id
        case .left, .right:
            guard let index = state.apps.firstIndex(where: { $0.id == state.selectedAppID }) else {
                return state
            }
            let offset = direction == .right ? 1 : state.apps.count - 1
            let app = state.apps[(index + offset) % state.apps.count]
            state.selectedAppID = app.id
            let focusedWindow = app.windows.min {
                if $0.lastFocusOrder == $1.lastFocusOrder {
                    return $0.id < $1.id
                }
                return $0.lastFocusOrder < $1.lastFocusOrder
            }
            state.focusedWindowID = focusedWindow?.id ?? app.windows[0].id
        }

        return state
    }
}
