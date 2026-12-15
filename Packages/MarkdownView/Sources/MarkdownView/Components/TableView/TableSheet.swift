import MarkdownParser

struct TableSheetContent {
    let contents: [[NSAttributedString]], columnAlignments: [RawTableColumnAlignment], theme: MarkdownTheme
    let linkHandler: ((LinkPayload, NSRange, CGPoint) -> Void)?, markdown: String, csv: Data

    @MainActor
    init(_ tableView: TableView) {
        contents = tableView.contents
        columnAlignments = tableView.columnAlignments
        theme = tableView.theme
        linkHandler = tableView.linkHandler
        markdown = tableView.markdown()
        csv = TableExport.csvData(rows: tableView.plainTextRows)
    }

    @MainActor
    func menuActions(from view: @escaping () -> UIView?, close: @escaping () -> Void) -> SheetMenuActions {
        SheetMenuActions.export(copyText: markdown, data: csv, fileName: "table.csv", from: view, close: close)
    }
}

/// Virtualized cell geometry for the full-table sheet; lookups use binary search over prefix offsets.
struct TableSheetGeometry: Equatable {
    static let empty = TableSheetGeometry(columnWidths: [], rowHeights: [])
    let columnWidths: [CGFloat], rowHeights: [CGFloat]
    private let columnOffsets: [CGFloat], rowOffsets: [CGFloat]

    init(columnWidths: [CGFloat], rowHeights: [CGFloat]) {
        self.columnWidths = columnWidths
        self.rowHeights = rowHeights
        columnOffsets = Self.offsets(of: columnWidths)
        rowOffsets = Self.offsets(of: rowHeights)
    }

    static func columnWidths(natural: [CGFloat], viewportWidth: CGFloat, edgeInset: CGFloat) -> [CGFloat] {
        guard !natural.isEmpty else { return [] }
        var widths = fittedTableColumnWidths(natural, to: max(0, viewportWidth - edgeInset * 2), outerPadding: 0)
        widths[0] += edgeInset
        widths[widths.count - 1] += edgeInset
        return widths
    }

    var contentSize: CGSize {
        CGSize(width: columnOffsets.last ?? 0, height: rowOffsets.last ?? 0)
    }

    var columnCount: Int {
        columnWidths.count
    }

    var rowCount: Int {
        rowHeights.count
    }

    func frame(row: Int, column: Int) -> CGRect {
        CGRect(x: columnOffsets[column], y: rowOffsets[row], width: columnWidths[column], height: rowHeights[row])
    }

    func rowFrame(_ row: Int) -> CGRect {
        CGRect(x: 0, y: rowOffsets[row], width: contentSize.width, height: rowHeights[row])
    }

    func headerFrame(column: Int, viewportTop: CGFloat) -> CGRect {
        var rect = frame(row: 0, column: column)
        rect.origin.y = max(0, viewportTop)
        return rect
    }

    func bodyRows(in rect: CGRect) -> Range<Int> {
        guard rowCount > 1, !rect.isEmpty else { return 1 ..< 1 }
        let first = max(1, Self.index(in: rowOffsets, at: rect.minY))
        return first ..< max(first, Self.index(in: rowOffsets, at: rect.maxY) + 1)
    }

    func columns(in rect: CGRect) -> Range<Int> {
        guard columnCount > 0, !rect.isEmpty else { return 0 ..< 0 }
        return Self.index(in: columnOffsets, at: rect.minX) ..< Self.index(in: columnOffsets, at: rect.maxX) + 1
    }

    private static func index(in offsets: [CGFloat], at value: CGFloat) -> Int {
        var low = 0, high = offsets.count - 2
        while low < high {
            let mid = (low + high + 1) / 2
            if offsets[mid] <= value {
                low = mid
            } else {
                high = mid - 1
            }
        }
        return low
    }

    private static func offsets(of sizes: [CGFloat]) -> [CGFloat] {
        var result: [CGFloat] = [0]
        result.reserveCapacity(sizes.count + 1)
        for size in sizes {
            result.append(result[result.count - 1] + size)
        }
        return result
    }
}

@MainActor
struct TableSheetModel {
    struct Cell { let text: NSAttributedString, textHeight: CGFloat }

    let metrics: TableLayoutMetrics, header: [Cell], body: [[Cell]], columnAlignments: [RawTableColumnAlignment]
    let naturalWidths: [CGFloat], headerHeight: CGFloat, bodyHeights: [CGFloat], sortText: [[String]]

    var columnCount: Int {
        header.count
    }

    func maximumTextWidth(isHeader: Bool) -> CGFloat {
        metrics.maximumTextWidth(accessoryWidth: isHeader ? TableHeaderAccessory.width : 0)
    }

    func order(for sort: TableSort?) -> [Int] {
        sort?.order(of: sortText) ?? Array(body.indices)
    }

    func rowHeights(in order: [Int]) -> [CGFloat] {
        [headerHeight] + order.map { bodyHeights[$0] }
    }

    init(content: TableSheetContent, metrics: TableLayoutMetrics) {
        self.metrics = metrics
        let alignments = content.columnAlignments, colCount = content.contents.first?.count ?? 0
        columnAlignments = alignments
        let rows = content.contents.filter { $0.count == colCount }
        let style = TableCellStyle(theme: content.theme), sizer = MarkdownTextLabelView()
        var widths = Array(repeating: metrics.minimumColumnWidth, count: colCount)

        func measure(_ row: [NSAttributedString], isHeader: Bool) -> (cells: [Cell], height: CGFloat) {
            let accessory: CGFloat = isHeader ? TableHeaderAccessory.width : 0
            sizer.preferredMaxLayoutWidth = metrics.maximumTextWidth(accessoryWidth: accessory)
            var height = metrics.minimumRowHeight
            let cells = row.enumerated().map { col, source in
                let text = style.styledText(from: source, isHeader: isHeader, alignment: alignments[safe: col] ?? .none)
                sizer.attributedText = text
                let intrinsic = sizer.intrinsicContentSize, cellSize = metrics.cellSize(for: intrinsic, accessoryWidth: accessory)
                widths[col] = max(widths[col], cellSize.width)
                height = max(height, cellSize.height)
                return Cell(text: text, textHeight: ceil(intrinsic.height))
            }
            return (cells, height)
        }

        if let first = rows.first {
            let m = measure(first, isHeader: true)
            header = m.cells
            headerHeight = m.height
        } else {
            header = []
            headerHeight = 0
        }
        let bodyMeasured = rows.dropFirst().map { measure($0, isHeader: false) }
        body = bodyMeasured.map(\.cells)
        bodyHeights = bodyMeasured.map(\.height)
        naturalWidths = widths
        sortText = rows.dropFirst().map { $0.map(\.string) }
    }
}
