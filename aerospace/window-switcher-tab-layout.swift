import Foundation

struct TabStripItem: Equatable {
    let index: Int
    let width: CGFloat
}

struct TabStripFrame: Equatable {
    let x: CGFloat
    let y: CGFloat
    let width: CGFloat
    let height: CGFloat
}

struct PositionedTabStripItem: Equatable {
    let index: Int
    let frame: TabStripFrame
}

enum TabStripLayout {
    static let spacing: CGFloat = 4
    static let horizontalTextPadding: CGFloat = 14
    static let minimumTabWidth: CGFloat = 40
    static let maximumTabWidth: CGFloat = 150

    static func positionedItems(
        _ items: [TabStripItem],
        horizontalInset: CGFloat,
        availableWidth: CGFloat,
        y: CGFloat,
        height: CGFloat
    ) -> [PositionedTabStripItem] {
        let itemsWidth = items.reduce(0) { $0 + $1.width }
            + spacing * CGFloat(max(0, items.count - 1))
        var x = horizontalInset + max(0, (availableWidth - itemsWidth) / 2)
        return items.map { item in
            defer { x += item.width + spacing }
            return PositionedTabStripItem(
                index: item.index,
                frame: TabStripFrame(x: x, y: y, width: item.width, height: height)
            )
        }
    }

    static func scrollOffset(
        currentOffset: CGFloat,
        selectedFrame: TabStripFrame,
        viewportWidth: CGFloat,
        contentWidth: CGFloat
    ) -> CGFloat {
        guard viewportWidth > 0 else { return 0 }
        let maximumOffset = max(0, contentWidth - viewportWidth)
        let currentOffset = min(max(0, currentOffset), maximumOffset)
        let leadingEdge = max(0, selectedFrame.x - spacing)
        let trailingEdge = min(contentWidth, selectedFrame.x + selectedFrame.width + spacing)

        if leadingEdge < currentOffset {
            return min(leadingEdge, maximumOffset)
        }
        if trailingEdge > currentOffset + viewportWidth {
            return min(max(0, trailingEdge - viewportWidth), maximumOffset)
        }
        return currentOffset
    }

    static func items(
        titles: [String],
        measureText: (String) -> CGFloat
    ) -> [TabStripItem] {
        titles.enumerated().map { index, title in
            let measuredWidth = measureText(title) + horizontalTextPadding
            let width = min(max(measuredWidth, minimumTabWidth), maximumTabWidth)
            return TabStripItem(index: index, width: width)
        }
    }
}
