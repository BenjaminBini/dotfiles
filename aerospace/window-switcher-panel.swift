import AppKit
import CoreGraphics
import Darwin

private struct WindowRecord: Codable {
    let appName: String
    let windowID: Int
    let windowTitle: String

    enum CodingKeys: String, CodingKey {
        case appName = "app-name"
        case windowID = "window-id"
        case windowTitle = "window-title"
    }
}

private struct PanelState: Codable {
    let focusedWindowID: Int
    let updatedAt: TimeInterval
    let windows: [WindowRecord]
}

private let fileManager = FileManager.default
private let runtimeDirectory = URL(
    fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"] ?? NSTemporaryDirectory(),
    isDirectory: true
)
private let userSuffix = String(getuid())
private let stateURL = runtimeDirectory.appendingPathComponent("aerospace-window-switcher-\(userSuffix).json")
private let lockURL = runtimeDirectory.appendingPathComponent("aerospace-window-switcher-\(userSuffix).lock", isDirectory: true)
private let lockPIDURL = lockURL.appendingPathComponent("pid")

private func writeState(from inputURL: URL, focusedWindowID: Int) throws {
    let input = try Data(contentsOf: inputURL)
    let windows = try JSONDecoder().decode([WindowRecord].self, from: input)
    let state = PanelState(
        focusedWindowID: focusedWindowID,
        updatedAt: Date().timeIntervalSince1970,
        windows: windows
    )
    let data = try JSONEncoder().encode(state)
    try data.write(to: stateURL, options: .atomic)
}

private func acquireServerLock() -> Bool {
    do {
        try fileManager.createDirectory(at: lockURL, withIntermediateDirectories: false)
        try String(getpid()).write(to: lockPIDURL, atomically: true, encoding: .utf8)
        return true
    } catch {
        guard
            let value = try? String(contentsOf: lockPIDURL, encoding: .utf8),
            let pid = pid_t(value.trimmingCharacters(in: .whitespacesAndNewlines))
        else {
            return false
        }

        errno = 0
        if kill(pid, 0) == 0 || errno == EPERM {
            return false
        }

        try? fileManager.removeItem(at: lockURL)
        do {
            try fileManager.createDirectory(at: lockURL, withIntermediateDirectories: false)
            try String(getpid()).write(to: lockPIDURL, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }
}

private func releaseServerLock() {
    guard
        let value = try? String(contentsOf: lockPIDURL, encoding: .utf8),
        value.trimmingCharacters(in: .whitespacesAndNewlines) == String(getpid())
    else {
        return
    }
    try? fileManager.removeItem(at: lockURL)
}

private final class PassivePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class TerminalPanelView: NSView {
    static let panelWidth: CGFloat = 360
    static let headerHeight: CGFloat = 48
    static let rowHeight: CGFloat = 25
    static let footerHeight: CGFloat = 24

    var state: PanelState {
        didSet { needsDisplay = true }
    }

    init(state: PanelState) {
        self.state = state
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    static func panelHeight(rowCount: Int, screen: NSScreen) -> CGFloat {
        let available = max(1, Int((screen.visibleFrame.height - 120 - headerHeight - footerHeight) / rowHeight))
        let visibleRows = min(max(rowCount, 1), available)
        return headerHeight + CGFloat(visibleRows) * rowHeight + footerHeight
    }

    private func terminalFont(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: size, weight: weight)
    }

    private func drawText(
        _ text: String,
        in rect: NSRect,
        size: CGFloat,
        color: NSColor,
        weight: NSFont.Weight = .regular,
        alignment: NSTextAlignment = .left
    ) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: terminalFont(size: size, weight: weight),
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ]
        (text as NSString).draw(
            in: rect,
            withAttributes: attributes
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let phosphor = NSColor(calibratedRed: 0.48, green: 1.0, blue: 0.36, alpha: 1.0)
        let phosphorDim = NSColor(calibratedRed: 0.32, green: 0.68, blue: 0.26, alpha: 1.0)
        let phosphorFaint = NSColor(calibratedRed: 0.25, green: 0.48, blue: 0.20, alpha: 1.0)
        let screenBlack = NSColor(calibratedRed: 0.018, green: 0.034, blue: 0.018, alpha: 0.97)

        screenBlack.setFill()
        bounds.fill()

        phosphor.withAlphaComponent(0.85).setStroke()
        let outerBorder = NSBezierPath(rect: bounds.insetBy(dx: 1.5, dy: 1.5))
        outerBorder.lineWidth = 1.5
        outerBorder.stroke()

        phosphorFaint.withAlphaComponent(0.65).setStroke()
        let innerBorder = NSBezierPath(rect: bounds.insetBy(dx: 5.5, dy: 5.5))
        innerBorder.lineWidth = 0.75
        innerBorder.stroke()

        let appName = state.windows.first?.appName.uppercased() ?? "UNKNOWN APP"
        drawText("CRT/WS", in: NSRect(x: 14, y: 10, width: 62, height: 15), size: 8.5, color: phosphorFaint, weight: .medium)
        drawText(appName, in: NSRect(x: 78, y: 8, width: 180, height: 18), size: 11.5, color: phosphor, weight: .semibold)
        drawText(
            String(format: "[%02d WIN]", state.windows.count),
            in: NSRect(x: bounds.width - 82, y: 10, width: 68, height: 15),
            size: 8.5,
            color: phosphorDim,
            weight: .medium,
            alignment: .right
        )

        phosphorFaint.setStroke()
        let divider = NSBezierPath()
        divider.move(to: NSPoint(x: 11, y: 34.5))
        divider.line(to: NSPoint(x: bounds.width - 11, y: 34.5))
        divider.lineWidth = 1
        divider.stroke()
        drawText("SELECT TARGET", in: NSRect(x: 14, y: 36, width: 110, height: 11), size: 7.5, color: phosphorFaint, weight: .medium)

        let rowCapacity = max(1, Int((bounds.height - Self.headerHeight - Self.footerHeight) / Self.rowHeight))
        let focusedIndex = state.windows.firstIndex { $0.windowID == state.focusedWindowID } ?? 0
        let maximumStart = max(0, state.windows.count - rowCapacity)
        let startIndex = min(max(0, focusedIndex - rowCapacity / 2), maximumStart)
        let endIndex = min(state.windows.count, startIndex + rowCapacity)

        for (visibleIndex, recordIndex) in (startIndex..<endIndex).enumerated() {
            let record = state.windows[recordIndex]
            let selected = record.windowID == state.focusedWindowID
            let rowY = Self.headerHeight + CGFloat(visibleIndex) * Self.rowHeight
            let rowRect = NSRect(x: 8, y: rowY, width: bounds.width - 16, height: Self.rowHeight - 2)

            if selected {
                phosphor.withAlphaComponent(0.92).setFill()
                rowRect.fill()
            } else if visibleIndex.isMultiple(of: 2) {
                phosphor.withAlphaComponent(0.035).setFill()
                rowRect.fill()
            }

            let prefix = selected ? ">" : " "
            let number = String(format: "%02d", recordIndex + 1)
            let title = record.windowTitle.isEmpty ? "(UNTITLED WINDOW)" : record.windowTitle
            let textColor = selected ? screenBlack : phosphorDim
            drawText(prefix, in: NSRect(x: 14, y: rowY + 4, width: 12, height: 17), size: 11, color: textColor, weight: .bold)
            drawText(number, in: NSRect(x: 31, y: rowY + 5, width: 23, height: 15), size: 9, color: textColor.withAlphaComponent(selected ? 0.72 : 0.62), weight: .medium)
            drawText(title, in: NSRect(x: 61, y: rowY + 3, width: bounds.width - 75, height: 18), size: 11, color: textColor, weight: selected ? .semibold : .regular)
        }

        let footerY = bounds.height - Self.footerHeight
        phosphorFaint.setStroke()
        let footerDivider = NSBezierPath()
        footerDivider.move(to: NSPoint(x: 11, y: footerY))
        footerDivider.line(to: NSPoint(x: bounds.width - 11, y: footerY))
        footerDivider.lineWidth = 1
        footerDivider.stroke()

        if startIndex > 0 || endIndex < state.windows.count {
            let before = startIndex
            let after = state.windows.count - endIndex
            drawText("BUFFER -\(before)/+\(after)", in: NSRect(x: 14, y: footerY + 6, width: 110, height: 13), size: 7.5, color: phosphorFaint, weight: .medium)
        } else {
            drawText("BUFFER READY", in: NSRect(x: 14, y: footerY + 6, width: 100, height: 13), size: 7.5, color: phosphorFaint, weight: .medium)
        }
        drawText("UP/DN CYCLE", in: NSRect(x: bounds.width - 112, y: footerY + 6, width: 98, height: 13), size: 7.5, color: phosphorDim, weight: .medium, alignment: .right)

        NSColor.black.withAlphaComponent(0.12).setFill()
        var scanlineY: CGFloat = 2
        while scanlineY < bounds.height {
            NSRect(x: 2, y: scanlineY, width: bounds.width - 4, height: 1).fill()
            scanlineY += 4
        }
    }
}

private func screenContaining(windowID: Int) -> NSScreen {
    if
        let windowInfo = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(windowID)) as? [[String: Any]],
        let boundsDictionary = windowInfo.first?[kCGWindowBounds as String] as? NSDictionary,
        let windowBounds = CGRect(dictionaryRepresentation: boundsDictionary),
        let matchingScreen = NSScreen.screens.first(where: { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return false
            }
            return CGDisplayBounds(CGDirectDisplayID(number.uint32Value)).contains(
                CGPoint(x: windowBounds.midX, y: windowBounds.midY)
            )
        })
    {
        return matchingScreen
    }

    let mouse = NSEvent.mouseLocation
    return NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens[0]
}

private final class PanelController: NSObject {
    private let panel: PassivePanel
    private let terminalView: TerminalPanelView
    private var timer: Timer?
    private var lastData: Data
    private var isDismissing = false

    init(state: PanelState, data: Data) {
        lastData = data
        terminalView = TerminalPanelView(state: state)
        panel = PassivePanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()

        panel.contentView = terminalView
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        updateFrame(for: state)

        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.07
            panel.animator().alphaValue = 1
        }

        timer = Timer.scheduledTimer(timeInterval: 0.05, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(timer!, forMode: .common)
    }

    private func updateFrame(for state: PanelState) {
        let screen = screenContaining(windowID: state.focusedWindowID)
        let height = TerminalPanelView.panelHeight(rowCount: state.windows.count, screen: screen)
        let visible = screen.visibleFrame
        let origin = NSPoint(
            x: visible.maxX - TerminalPanelView.panelWidth - 24,
            y: visible.minY + 68
        )
        panel.setFrame(
            NSRect(x: origin.x, y: origin.y, width: TerminalPanelView.panelWidth, height: height),
            display: true
        )
    }

    @objc private func tick() {
        guard !isDismissing else { return }

        if let data = try? Data(contentsOf: stateURL), data != lastData,
           let state = try? JSONDecoder().decode(PanelState.self, from: data) {
            lastData = data
            terminalView.state = state
            updateFrame(for: state)
            panel.orderFrontRegardless()
        }

        guard
            let state = try? JSONDecoder().decode(PanelState.self, from: lastData),
            Date().timeIntervalSince1970 - state.updatedAt > 1.35
        else {
            return
        }

        isDismissing = true
        timer?.invalidate()
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.12
            panel.animator().alphaValue = 0
        }, completionHandler: {
            NSApplication.shared.terminate(nil)
        })
    }
}

guard CommandLine.arguments.count == 3 else {
    fputs("usage: window-switcher-panel <windows-json> <focused-window-id>\n", stderr)
    exit(64)
}

let inputURL = URL(fileURLWithPath: CommandLine.arguments[1])
guard let focusedWindowID = Int(CommandLine.arguments[2]) else {
    fputs("invalid focused window id\n", stderr)
    exit(64)
}

do {
    try writeState(from: inputURL, focusedWindowID: focusedWindowID)
} catch {
    fputs("unable to prepare window panel: \(error)\n", stderr)
    exit(1)
}

guard acquireServerLock() else {
    exit(0)
}
defer { releaseServerLock() }

guard
    let initialData = try? Data(contentsOf: stateURL),
    let initialState = try? JSONDecoder().decode(PanelState.self, from: initialData)
else {
    exit(1)
}

private let application = NSApplication.shared
application.setActivationPolicy(.accessory)
private let controller = PanelController(state: initialState, data: initialData)
withExtendedLifetime(controller) {
    application.run()
}
