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

private func tabWidthsFollowMeasuredAppTitles() throws {
    let items = TabStripLayout.items(
        titles: ["EDGE", "SYSTEM SETTINGS"],
        measureText: { CGFloat($0.count * 8) }
    )

    try expect(items.map(\.index), equals: [0, 1], "both fitting tabs should remain visible")
    try expect(items.map(\.width), equals: [46, 134], "tab width should equal measured title width plus padding")
}

private func positionedTabsKeepTheRowStationary() throws {
    func positionedItems() -> [PositionedTabStripItem] {
        let items = TabStripLayout.items(
            titles: ["EDGE", "SETTINGS"],
            measureText: { CGFloat($0.count * 8) }
        )
        return TabStripLayout.positionedItems(
            items,
            horizontalInset: 10,
            availableWidth: 220,
            y: 5,
            height: 25
        )
    }

    let beforeSwitch = positionedItems()
    let afterSwitch = positionedItems()

    try expect(
        afterSwitch,
        equals: beforeSwitch,
        "tab frames should remain fixed while the selection moves between them"
    )
}

private func selectingHiddenTabScrollsJustEnoughToRevealIt() throws {
    let offset = TabStripLayout.scrollOffset(
        currentOffset: 0,
        selectedFrame: TabStripFrame(x: 180, y: 5, width: 50, height: 25),
        viewportWidth: 200,
        contentWidth: 300
    )

    try expect(offset, equals: 34, "scrolling should reveal the selected tab with standard spacing")
}

private func selectingVisibleTabKeepsCurrentScrollPosition() throws {
    let offset = TabStripLayout.scrollOffset(
        currentOffset: 20,
        selectedFrame: TabStripFrame(x: 50, y: 5, width: 50, height: 25),
        viewportWidth: 200,
        contentWidth: 300
    )

    try expect(offset, equals: 20, "visible adjacent tabs should not move the row")
}

@main
private struct WindowSwitcherTabLayoutTests {
    static func main() throws {
        try tabWidthsFollowMeasuredAppTitles()
        print("PASS tabWidthsFollowMeasuredAppTitles")
        try positionedTabsKeepTheRowStationary()
        print("PASS positionedTabsKeepTheRowStationary")
        try selectingHiddenTabScrollsJustEnoughToRevealIt()
        print("PASS selectingHiddenTabScrollsJustEnoughToRevealIt")
        try selectingVisibleTabKeepsCurrentScrollPosition()
        print("PASS selectingVisibleTabKeepsCurrentScrollPosition")
    }
}
