import AppKit
import Darwin
import Foundation
import QuartzCore

private let fileManager = FileManager.default
private let runtimeDirectory = URL(
    fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"] ?? NSTemporaryDirectory(),
    isDirectory: true
)
private let userSuffix = String(getuid())
private let stateURL = runtimeDirectory.appendingPathComponent("aerospace-window-switcher-\(userSuffix).json")
private let navigationLockURL = runtimeDirectory.appendingPathComponent("aerospace-window-switcher-navigation-\(userSuffix).flock")
private let panelLockURL = runtimeDirectory.appendingPathComponent("aerospace-window-switcher-panel-\(userSuffix).flock")
private let altTabExecutableURL = URL(fileURLWithPath: "/Applications/AltTab.app/Contents/MacOS/AltTab")

private enum SwitcherRuntimeError: LocalizedError {
    case invalidDirection(String)
    case missingAltTab
    case processFailed(arguments: [String], status: Int32, message: String)
    case navigationBusy

    var errorDescription: String? {
        switch self {
        case let .invalidDirection(value):
            "invalid direction '\(value)'; expected up, down, left, or right"
        case .missingAltTab:
            "AltTab is required at \(altTabExecutableURL.path)"
        case let .processFailed(arguments, status, message):
            "AltTab \(arguments.joined(separator: " ")) failed with status \(status): \(message)"
        case .navigationBusy:
            "window switcher navigation remained busy for too long"
        }
    }
}

private final class FileProcessLock {
    private let descriptor: Int32
    private var isOwned = false

    init(fileURL: URL) {
        descriptor = open(fileURL.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
    }

    func acquire(waitingUpTo timeout: TimeInterval) -> Bool {
        guard descriptor >= 0 else { return false }
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
                isOwned = true
                return true
            }
            guard errno == EWOULDBLOCK || errno == EAGAIN else {
                return false
            }
            if timeout == 0 {
                return false
            }
            usleep(5_000)
        } while Date() < deadline
        return false
    }

    func release() {
        guard isOwned else { return }
        _ = flock(descriptor, LOCK_UN)
        isOwned = false
    }

    deinit {
        release()
        if descriptor >= 0 {
            close(descriptor)
        }
    }
}

private struct AltTabAdapter {
    func snapshot() throws -> AltTabSnapshot {
        let data = try run(arguments: ["--detailed-list"])
        return try JSONDecoder().decode(AltTabSnapshot.self, from: data)
    }

    func focus(windowID: Int) throws {
        _ = try run(arguments: ["--focus=\(windowID)"])
    }

    private func run(arguments: [String]) throws -> Data {
        guard fileManager.isExecutableFile(atPath: altTabExecutableURL.path) else {
            throw SwitcherRuntimeError.missingAltTab
        }

        let process = Process()
        let output = Pipe()
        let errors = Pipe()
        process.executableURL = altTabExecutableURL
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let errorData = errors.fileHandleForReading.readDataToEndOfFile()

        guard process.terminationStatus == 0 else {
            let message = String(data: errorData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown error"
            throw SwitcherRuntimeError.processFailed(
                arguments: arguments,
                status: process.terminationStatus,
                message: message
            )
        }
        return data
    }
}

private func readState() -> SwitcherState? {
    guard let data = try? Data(contentsOf: stateURL) else { return nil }
    return try? JSONDecoder().decode(SwitcherState.self, from: data)
}

private func writeState(_ state: SwitcherState) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let data = try encoder.encode(state)
    try data.write(to: stateURL, options: .atomic)
    return data
}

private func focusOrRollback(
    adapter: AltTabAdapter,
    windowID: Int,
    rollbackState: SwitcherState
) -> Result<Void, Error> {
    Result {
        do {
            try adapter.focus(windowID: windowID)
        } catch {
            _ = try? writeState(rollbackState)
            throw error
        }
    }
}

private final class PassivePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct AppTabStripPresentation {
    let items: [PositionedTabStripItem]
    let contentWidth: CGFloat
    let viewportInset: CGFloat
    let viewportWidth: CGFloat
    let showsOverflow: Bool

    func frame(for index: Int) -> NSRect? {
        guard let frame = items.first(where: { $0.index == index })?.frame else {
            return nil
        }
        return NSRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
    }
}

private final class AppTabStripContentView: NSView {
    private var apps: [SwitcherApp] = []
    private var selectedAppID = ""
    private var presentation = AppTabStripPresentation(
        items: [],
        contentWidth: 0,
        viewportInset: 0,
        viewportWidth: 0,
        showsOverflow: false
    )

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    func update(
        apps: [SwitcherApp],
        selectedAppID: String,
        presentation: AppTabStripPresentation
    ) {
        self.apps = apps
        self.selectedAppID = selectedAppID
        self.presentation = presentation
        needsDisplay = true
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
        (text as NSString).draw(in: rect, withAttributes: attributes)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let phosphor = NSColor(calibratedRed: 0.48, green: 1.0, blue: 0.36, alpha: 1.0)
        let phosphorDim = NSColor(calibratedRed: 0.32, green: 0.68, blue: 0.26, alpha: 1.0)
        let phosphorFaint = NSColor(calibratedRed: 0.25, green: 0.48, blue: 0.20, alpha: 1.0)
        let screenBlack = NSColor(calibratedRed: 0.018, green: 0.034, blue: 0.018, alpha: 0.97)

        for item in presentation.items {
            let app = apps[item.index]
            let isSelected = app.id == selectedAppID
            let tabRect = NSRect(
                x: item.frame.x,
                y: item.frame.y,
                width: item.frame.width,
                height: item.frame.height
            )

            if !isSelected {
                phosphor.withAlphaComponent(0.04).setFill()
                tabRect.fill()
                phosphorFaint.withAlphaComponent(0.8).setStroke()
                let border = NSBezierPath(rect: tabRect.insetBy(dx: 0.5, dy: 0.5))
                border.lineWidth = 0.75
                border.stroke()
            }

            drawText(
                app.name.uppercased(),
                in: tabRect.insetBy(dx: 7, dy: 6),
                size: 8.5,
                color: isSelected ? screenBlack : phosphorDim,
                weight: isSelected ? .bold : .medium,
                alignment: .center
            )
        }

        NSColor.black.withAlphaComponent(0.12).setFill()
        var scanlineY: CGFloat = 2
        while scanlineY < bounds.height {
            NSRect(x: 2, y: scanlineY, width: bounds.width - 4, height: 1).fill()
            scanlineY += 4
        }
    }
}

private final class AppTabStripRowView: NSView {
    override var isFlipped: Bool { true }
}

private final class AppTabStripView: NSView {
    private let viewportView = NSView(frame: .zero)
    private let rowView = AppTabStripRowView(frame: .zero)
    private let contentView = AppTabStripContentView(frame: .zero)
    private let selectionView = NSView(frame: .zero)
    private var apps: [SwitcherApp]
    private var selectedAppID: String
    private var scrollOffset: CGFloat = 0
    private var showsOverflow = false
    private var lastLayoutSize = NSSize.zero

    init(apps: [SwitcherApp], selectedAppID: String) {
        self.apps = apps
        self.selectedAppID = selectedAppID
        super.init(frame: .zero)

        wantsLayer = true
        layer?.masksToBounds = true
        viewportView.wantsLayer = true
        viewportView.layer?.masksToBounds = true
        rowView.wantsLayer = true
        selectionView.wantsLayer = true
        selectionView.layer?.backgroundColor = NSColor(
            calibratedRed: 0.48,
            green: 1.0,
            blue: 0.36,
            alpha: 0.92
        ).cgColor

        addSubview(viewportView)
        viewportView.addSubview(rowView)
        rowView.addSubview(selectionView)
        rowView.addSubview(contentView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        guard bounds.size != lastLayoutSize else { return }
        lastLayoutSize = bounds.size
        refresh(animated: false)
    }

    func update(apps: [SwitcherApp], selectedAppID: String) {
        let selectionChanged = self.selectedAppID != selectedAppID
        self.apps = apps
        self.selectedAppID = selectedAppID
        refresh(animated: selectionChanged)
    }

    private func presentation() -> AppTabStripPresentation {
        guard !apps.isEmpty else {
            return AppTabStripPresentation(
                items: [],
                contentWidth: 0,
                viewportInset: 0,
                viewportWidth: 0,
                showsOverflow: false
            )
        }

        let font = NSFont.monospacedSystemFont(ofSize: 8.5, weight: .bold)
        let titles = apps.map { $0.name.uppercased() }
        let measureText: (String) -> CGFloat = { title in
            (title as NSString).size(withAttributes: [.font: font]).width
        }
        let items = TabStripLayout.items(
            titles: titles,
            measureText: measureText
        )
        let naturalWidth = items.reduce(0) { $0 + $1.width }
            + TabStripLayout.spacing * CGFloat(max(0, items.count - 1))
        let standardViewportWidth = max(0, bounds.width - 20)
        let showsOverflow = naturalWidth > standardViewportWidth
        let viewportInset: CGFloat = showsOverflow ? 24 : 10
        let viewportWidth = max(0, bounds.width - viewportInset * 2)
        let contentWidth = max(naturalWidth, viewportWidth)
        let positionedItems = TabStripLayout.positionedItems(
            items,
            horizontalInset: 0,
            availableWidth: contentWidth,
            y: 5,
            height: 25
        )
        return AppTabStripPresentation(
            items: positionedItems,
            contentWidth: contentWidth,
            viewportInset: viewportInset,
            viewportWidth: viewportWidth,
            showsOverflow: showsOverflow
        )
    }

    private func refresh(animated: Bool) {
        let presentation = presentation()
        showsOverflow = presentation.showsOverflow
        needsDisplay = true

        viewportView.frame = NSRect(
            x: presentation.viewportInset,
            y: 0,
            width: presentation.viewportWidth,
            height: bounds.height
        )
        rowView.setFrameSize(NSSize(width: presentation.contentWidth, height: bounds.height))
        contentView.frame = rowView.bounds
        contentView.update(
            apps: apps,
            selectedAppID: selectedAppID,
            presentation: presentation
        )

        guard
            let selectedIndex = apps.firstIndex(where: { $0.id == selectedAppID }),
            let targetFrame = presentation.frame(for: selectedIndex)
        else {
            selectionView.isHidden = true
            return
        }

        let targetOffset = TabStripLayout.scrollOffset(
            currentOffset: scrollOffset,
            selectedFrame: TabStripFrame(
                x: targetFrame.minX,
                y: targetFrame.minY,
                width: targetFrame.width,
                height: targetFrame.height
            ),
            viewportWidth: presentation.viewportWidth,
            contentWidth: presentation.contentWidth
        )
        let rowOrigin = NSPoint(x: -targetOffset, y: 0)
        let scrollChanged = abs(targetOffset - scrollOffset) > 0.5
        scrollOffset = targetOffset
        selectionView.isHidden = false

        guard animated, !selectionView.frame.isEmpty else {
            rowView.setFrameOrigin(rowOrigin)
            selectionView.frame = targetFrame
            return
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.08
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            selectionView.animator().frame = targetFrame
            if scrollChanged {
                rowView.animator().setFrameOrigin(rowOrigin)
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let phosphorFaint = NSColor(calibratedRed: 0.25, green: 0.48, blue: 0.20, alpha: 1.0)
        phosphorFaint.setStroke()
        let divider = NSBezierPath()
        divider.move(to: NSPoint(x: 11, y: 0.5))
        divider.line(to: NSPoint(x: bounds.width - 11, y: 0.5))
        divider.lineWidth = 1
        divider.stroke()

        guard showsOverflow else { return }
        let font = NSFont.monospacedSystemFont(ofSize: 9, weight: .bold)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: phosphorFaint,
        ]
        ("<" as NSString).draw(
            in: NSRect(x: 8, y: 11, width: 12, height: 14),
            withAttributes: attributes
        )
        (">" as NSString).draw(
            in: NSRect(x: bounds.width - 20, y: 11, width: 12, height: 14),
            withAttributes: attributes
        )
    }
}

private final class TerminalPanelView: NSView {
    static let panelWidth: CGFloat = 360
    static let headerHeight: CGFloat = 48
    static let rowHeight: CGFloat = 25
    static let footerHeight: CGFloat = 24
    static let tabStripHeight: CGFloat = 34

    private let tabStripView: AppTabStripView

    var state: SwitcherState {
        didSet {
            tabStripView.update(
                apps: state.apps,
                selectedAppID: state.selectedAppID
            )
            needsDisplay = true
        }
    }

    init(state: SwitcherState) {
        self.state = state
        tabStripView = AppTabStripView(apps: state.apps, selectedAppID: state.selectedAppID)
        super.init(frame: .zero)
        wantsLayer = true
        addSubview(tabStripView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        tabStripView.frame = NSRect(
            x: 0,
            y: bounds.height - Self.tabStripHeight,
            width: bounds.width,
            height: Self.tabStripHeight
        )
    }

    private var selectedApp: SwitcherApp? {
        state.apps.first(where: { $0.id == state.selectedAppID })
    }

    static func panelHeight(rowCount: Int, screen: NSScreen) -> CGFloat {
        let fixedHeight = headerHeight + footerHeight + tabStripHeight
        let available = max(1, Int((screen.visibleFrame.height - 120 - fixedHeight) / rowHeight))
        let visibleRows = min(max(rowCount, 1), available)
        return fixedHeight + CGFloat(visibleRows) * rowHeight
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
        (text as NSString).draw(in: rect, withAttributes: attributes)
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

        let app = selectedApp
        let appIndex = state.apps.firstIndex(where: { $0.id == state.selectedAppID }) ?? 0
        drawText("CRT/WS", in: NSRect(x: 14, y: 9, width: 62, height: 15), size: 8.5, color: phosphorFaint, weight: .medium)
        drawText(
            String(format: "APP %02d/%02d", appIndex + 1, state.apps.count),
            in: NSRect(x: 84, y: 9, width: 120, height: 15),
            size: 8.5,
            color: phosphorDim,
            weight: .medium
        )
        drawText(
            String(format: "[%02d WIN]", app?.windows.count ?? 0),
            in: NSRect(x: bounds.width - 82, y: 9, width: 68, height: 15),
            size: 8.5,
            color: phosphorDim,
            weight: .medium,
            alignment: .right
        )

        phosphorFaint.setStroke()
        let divider = NSBezierPath()
        divider.move(to: NSPoint(x: 11, y: 33.5))
        divider.line(to: NSPoint(x: bounds.width - 11, y: 33.5))
        divider.lineWidth = 1
        divider.stroke()
        drawText("SELECT TARGET", in: NSRect(x: 14, y: 36, width: 110, height: 11), size: 7.5, color: phosphorFaint, weight: .medium)

        let windows = app?.windows ?? []
        let fixedHeight = Self.headerHeight + Self.footerHeight + Self.tabStripHeight
        let rowCapacity = max(1, Int((bounds.height - fixedHeight) / Self.rowHeight))
        let focusedIndex = windows.firstIndex { $0.id == state.focusedWindowID } ?? 0
        let maximumStart = max(0, windows.count - rowCapacity)
        let startIndex = min(max(0, focusedIndex - rowCapacity / 2), maximumStart)
        let endIndex = min(windows.count, startIndex + rowCapacity)

        for (visibleIndex, recordIndex) in (startIndex..<endIndex).enumerated() {
            let window = windows[recordIndex]
            let isSelected = window.id == state.focusedWindowID
            let rowY = Self.headerHeight + CGFloat(visibleIndex) * Self.rowHeight
            let rowRect = NSRect(x: 8, y: rowY, width: bounds.width - 16, height: Self.rowHeight - 2)

            if isSelected {
                phosphor.withAlphaComponent(0.92).setFill()
                rowRect.fill()
            } else if visibleIndex.isMultiple(of: 2) {
                phosphor.withAlphaComponent(0.035).setFill()
                rowRect.fill()
            }

            let prefix = isSelected ? ">" : " "
            let number = String(format: "%02d", recordIndex + 1)
            let title = window.title.isEmpty ? "(UNTITLED WINDOW)" : window.title
            let textColor = isSelected ? screenBlack : phosphorDim
            drawText(prefix, in: NSRect(x: 14, y: rowY + 4, width: 12, height: 17), size: 11, color: textColor, weight: .bold)
            drawText(number, in: NSRect(x: 31, y: rowY + 5, width: 23, height: 15), size: 9, color: textColor.withAlphaComponent(isSelected ? 0.72 : 0.62), weight: .medium)
            drawText(title, in: NSRect(x: 61, y: rowY + 3, width: bounds.width - 75, height: 18), size: 11, color: textColor, weight: isSelected ? .semibold : .regular)
        }

        let footerY = bounds.height - Self.tabStripHeight - Self.footerHeight
        phosphorFaint.setStroke()
        let footerDivider = NSBezierPath()
        footerDivider.move(to: NSPoint(x: 11, y: footerY))
        footerDivider.line(to: NSPoint(x: bounds.width - 11, y: footerY))
        footerDivider.lineWidth = 1
        footerDivider.stroke()

        if startIndex > 0 || endIndex < windows.count {
            drawText(
                "BUFFER -\(startIndex)/+\(windows.count - endIndex)",
                in: NSRect(x: 14, y: footerY + 6, width: 110, height: 13),
                size: 7.5,
                color: phosphorFaint,
                weight: .medium
            )
        } else {
            drawText("BUFFER READY", in: NSRect(x: 14, y: footerY + 6, width: 100, height: 13), size: 7.5, color: phosphorFaint, weight: .medium)
        }
        drawText("UP/DN WIN  LT/RT APP", in: NSRect(x: bounds.width - 178, y: footerY + 6, width: 164, height: 13), size: 7.5, color: phosphorDim, weight: .medium, alignment: .right)

        NSColor.black.withAlphaComponent(0.12).setFill()
        var scanlineY: CGFloat = 2
        while scanlineY < bounds.height {
            NSRect(x: 2, y: scanlineY, width: bounds.width - 4, height: 1).fill()
            scanlineY += 4
        }
    }
}

private final class PanelController: NSObject {
    private let panel: PassivePanel
    private let terminalView: TerminalPanelView
    private var timer: Timer?
    private var lastData: Data
    private var isDismissing = false

    init(state: SwitcherState, data: Data) {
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

        timer = Timer.scheduledTimer(timeInterval: 1.0 / 60.0, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(timer!, forMode: .common)
    }

    private func updateFrame(for state: SwitcherState) {
        guard let screen = NSScreen.screens.first else { return }
        let rowCount = state.apps.first(where: { $0.id == state.selectedAppID })?.windows.count ?? 1
        let height = TerminalPanelView.panelHeight(rowCount: rowCount, screen: screen)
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
           let state = try? JSONDecoder().decode(SwitcherState.self, from: data) {
            lastData = data
            terminalView.state = state
            updateFrame(for: state)
            panel.orderFrontRegardless()
        }

        guard
            let state = try? JSONDecoder().decode(SwitcherState.self, from: lastData),
            Date().timeIntervalSince1970 - state.updatedAt > WindowSwitcherNavigation.sessionTimeout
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

@main
private enum WindowSwitcherMain {
    static func main() {
        do {
            try run()
        } catch {
            fputs("window switcher: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    private static func run() throws {
        guard CommandLine.arguments.count == 2 else {
            throw SwitcherRuntimeError.invalidDirection(CommandLine.arguments.dropFirst().joined(separator: " "))
        }
        let rawDirection = CommandLine.arguments[1]
        guard let direction = NavigationDirection(rawValue: rawDirection) else {
            throw SwitcherRuntimeError.invalidDirection(rawDirection)
        }

        let navigationLock = FileProcessLock(fileURL: navigationLockURL)
        guard navigationLock.acquire(waitingUpTo: 2) else {
            throw SwitcherRuntimeError.navigationBusy
        }

        let adapter = AltTabAdapter()
        let snapshot = try adapter.snapshot()
        let now = Date().timeIntervalSince1970
        let rollbackState = try WindowSwitcherNavigation.currentState(snapshot: snapshot, now: now)
        let state = try WindowSwitcherNavigation.navigate(
            direction,
            snapshot: snapshot,
            previousState: readState(),
            now: now
        )
        let stateData = try writeState(state)

        let panelLock = FileProcessLock(fileURL: panelLockURL)
        guard panelLock.acquire(waitingUpTo: 0) else {
            let focusResult = focusOrRollback(
                adapter: adapter,
                windowID: state.focusedWindowID,
                rollbackState: rollbackState
            )
            navigationLock.release()
            try focusResult.get()
            return
        }
        defer { panelLock.release() }

        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let controller = PanelController(state: state, data: stateData)
        DispatchQueue.global(qos: .userInteractive).async {
            let focusResult = focusOrRollback(
                adapter: adapter,
                windowID: state.focusedWindowID,
                rollbackState: rollbackState
            )
            if case let .failure(error) = focusResult {
                fputs("window switcher: \(error.localizedDescription)\n", stderr)
            }
            navigationLock.release()
        }
        withExtendedLifetime(controller) {
            application.run()
        }
    }
}
